#!/usr/bin/env node
import fs from 'fs';
import path from 'path';
import { createClient } from '@supabase/supabase-js';
import { loadEnvByMode, extractProjectRef, isPlaceholderValue } from './lib/envLoader.mjs';

const KNOWN_PROD_PROJECT_REF = 'nbuulvdfxnmfdicbisxq';

const FALLBACK_9_ACCOUNTS = [
  { email: 'admin01@gocpos.vn', name: 'VÕ NHẬT PHƯƠNG', role: 'admin', status: 'active', branch_id: 'main' },
  { email: 'admin02@gocpos.vn', name: 'Lê Quốc Hưng', role: 'admin', status: 'active', branch_id: 'main' },
  { email: 'manager01@gocpos.vn', name: 'HỒ MINH HIẾU', role: 'manager', status: 'active', branch_id: 'main' },
  { email: 'manager02@gocpos.vn', name: 'Phạm Thu Thảo', role: 'manager', status: 'active', branch_id: 'main' },
  { email: 'staff01@gocpos.vn', name: 'CAO ANH THƯ', role: 'staff', status: 'active', branch_id: 'main' },
  { email: 'staff02@gocpos.vn', name: 'Đặng Minh Tuấn', role: 'staff', status: 'active', branch_id: 'main' },
  { email: 'staff03@gocpos.vn', name: 'Võ Thị Quỳnh', role: 'staff', status: 'active', branch_id: 'main' },
  { email: 'barista@gocpos.vn', name: 'Phạm Minh Quân', role: 'barista', status: 'active', branch_id: 'main' },
  { email: 'barista01@gocpos.vn', name: 'Phạm Minh Quân', role: 'barista', status: 'active', branch_id: 'main' }
];

const REQUIRED_TABLES = [
  'categories',
  'menu_items',
  'toppings',
  'product_toppings',
  'tables',
  'orders',
  'settings',
  'profiles',
  'user_roles',
  'staff_profiles',
  'payments'
];

function fail(message) {
  console.error(`\n❌ ${message}`);
  process.exit(1);
}

async function verifyTargetSchema(targetAdmin) {
  const missing = [];
  for (const table of REQUIRED_TABLES) {
    const { error } = await targetAdmin.from(table).select('*', { head: true, count: 'exact' });
    if (error && (error.code === 'PGRST205' || error.message?.includes('schema cache') || error.message?.includes('does not exist'))) {
      missing.push(table);
    }
  }
  return missing;
}

async function cloneBaselineData(sourceClient, targetAdmin) {
  console.log('\n[2/3] Đồng bộ dữ liệu nền từ Production (Read-Only) → Staging...');

  const steps = [
    { table: 'categories', onConflict: 'id', transform: (rows) => rows },
    { table: 'toppings', onConflict: 'id', transform: (rows) => rows },
    { table: 'menu_items', onConflict: 'id', transform: (rows) => rows },
    { table: 'product_toppings', onConflict: 'product_id,topping_id', transform: (rows) => rows },
    {
      table: 'tables',
      onConflict: 'id',
      // Reset toàn bộ bàn về trạng thái trống để không trỏ vào 327 đơn hàng cũ không được clone
      transform: (rows) =>
        rows.map((t) => ({
          ...t,
          status: 'empty',
          active_order_id: null,
          customer_count: 0,
          seated_at: null,
          ...(Object.prototype.hasOwnProperty.call(t, 'billing_lock') ? { billing_lock: null } : {})
        }))
    },
    { table: 'settings', onConflict: 'key', transform: (rows) => rows },
    { table: 'store_settings', onConflict: 'store_id', transform: (rows) => rows, optional: true }
  ];

  for (const step of steps) {
    const { data, error } = await sourceClient.from(step.table).select('*');
    if (error) {
      if (step.optional) {
        console.log(`  ℹ Bỏ qua ${step.table} (không đọc được từ nguồn: ${error.message})`);
        continue;
      }
      fail(`Không đọc được bảng ${step.table} từ Production: ${error.message}`);
    }

    const rows = step.transform(data || []);
    if (rows.length === 0) {
      console.log(`  • ${step.table}: 0 bản ghi (bỏ qua)`);
      continue;
    }

    const { error: upsertErr } = await targetAdmin
      .from(step.table)
      .upsert(rows, { onConflict: step.onConflict });

    if (upsertErr) {
      if (step.optional) {
        console.log(`  ⚠️ Upsert ${step.table} thất bại (tùy chọn): ${upsertErr.message}`);
        continue;
      }
      fail(`Lỗi ghi bảng ${step.table} sang Staging: ${upsertErr.message}`);
    }
    console.log(`  ✅ ${step.table}: đã đồng bộ ${rows.length} bản ghi`);
  }
}

async function fetchSourceAccounts(sourceClient) {
  if (!sourceClient) return FALLBACK_9_ACCOUNTS;

  const [{ data: profiles, error: pErr }, { data: roles, error: rErr }] = await Promise.all([
    sourceClient.from('profiles').select('id, email, name, phone, role, status, branch_id'),
    sourceClient.from('user_roles').select('user_id, role')
  ]);

  if (pErr || !Array.isArray(profiles) || profiles.length === 0) {
    console.log('  ℹ Không đọc được danh sách profiles từ Production — dùng danh sách 9 tài khoản chuẩn.');
    return FALLBACK_9_ACCOUNTS;
  }

  const roleMap = new Map();
  if (!rErr && Array.isArray(roles)) {
    for (const r of roles) roleMap.set(r.user_id, r.role);
  }

  return profiles
    .filter((p) => p.email)
    .map((p) => ({
      email: String(p.email).trim().toLowerCase(),
      name: p.name || 'Nhân viên',
      phone: p.phone || '',
      role: roleMap.get(p.id) || p.role || 'staff',
      status: p.status === 'active' ? 'active' : 'active',
      branch_id: p.branch_id || 'main'
    }));
}

async function syncStagingAccounts(sourceClient, targetAdmin, defaultPassword) {
  console.log('\n[3/3] Khởi tạo & đồng bộ tài khoản + phân quyền (RBAC) trên Staging...');

  const accounts = await fetchSourceAccounts(sourceClient);
  const { data: usersData, error: listErr } = await targetAdmin.auth.admin.listUsers({ perPage: 200 });
  if (listErr) {
    fail(`Không thể truy vấn Supabase Auth Admin trên Staging (kiểm tra SUPABASE_SERVICE_ROLE_KEY): ${listErr.message}`);
  }

  const existingUsers = usersData?.users || [];
  const report = [];

  for (const acc of accounts) {
    let authUser = existingUsers.find((u) => u.email?.toLowerCase() === acc.email.toLowerCase());
    let action = 'created';

    if (authUser) {
      action = 'updated';
      const { data, error } = await targetAdmin.auth.admin.updateUserById(authUser.id, {
        password: defaultPassword,
        email_confirm: true,
        user_metadata: { name: acc.name, role: acc.role, phone: acc.phone || '' }
      });
      if (error) {
        console.error(`  ❌ Lỗi cập nhật Auth user ${acc.email}: ${error.message}`);
        continue;
      }
      authUser = data.user;
    } else {
      const { data, error } = await targetAdmin.auth.admin.createUser({
        email: acc.email,
        password: defaultPassword,
        email_confirm: true,
        user_metadata: { name: acc.name, role: acc.role, phone: acc.phone || '' }
      });
      if (error) {
        console.error(`  ❌ Lỗi tạo Auth user ${acc.email}: ${error.message}`);
        continue;
      }
      authUser = data.user;
    }

    const userId = authUser.id;
    const now = new Date().toISOString();

    const { error: profileErr } = await targetAdmin.from('profiles').upsert(
      {
        id: userId,
        email: acc.email,
        name: acc.name,
        phone: acc.phone || '',
        role: acc.role,
        status: acc.status || 'active',
        branch_id: acc.branch_id || 'main',
        is_demo: false,
        updated_at: now
      },
      { onConflict: 'id' }
    );
    if (profileErr) {
      console.error(`  ⚠️ Lỗi ghi profiles cho ${acc.email}: ${profileErr.message}`);
    }

    const { error: roleErr } = await targetAdmin.from('user_roles').upsert(
      { user_id: userId, role: acc.role, updated_at: now },
      { onConflict: 'user_id' }
    );
    if (roleErr) {
      console.error(`  ⚠️ Lỗi ghi user_roles cho ${acc.email}: ${roleErr.message}`);
    }

    // staff_profiles có check constraint cũ ('admin','staff','manager') nên chỉ ghi với 3 role này
    if (['admin', 'manager', 'staff'].includes(acc.role)) {
      await targetAdmin.from('staff_profiles').upsert(
        {
          id: userId,
          name: acc.name,
          email: acc.email,
          phone: acc.phone || '',
          role: acc.role,
          status: acc.status || 'active',
          branch_id: acc.branch_id || 'main',
          updated_at: now
        },
        { onConflict: 'id' }
      );
    }

    report.push({ email: acc.email, name: acc.name, role: acc.role, userId, action });
    console.log(`  ✅ [${acc.role.toUpperCase()}] ${acc.email} (${acc.name}) — ${action}`);
  }

  const credPath = path.resolve('.env.staging.credentials');
  const credContent = [
    '# GÓC POS — THÔNG TIN TÀI KHOẢN MÔI TRƯỜNG TEST / STAGING',
    `# Tự động tạo lúc: ${new Date().toISOString()}`,
    '# File này nằm trong .gitignore — không commit lên Git.',
    `# Mật khẩu chung trên Staging: ${defaultPassword}`,
    '',
    ...report.map(
      (r) =>
        `[${r.role.toUpperCase()}] ${r.name}\nEmail: ${r.email}\nPassword: ${defaultPassword}\nUser ID: ${r.userId}\n`
    )
  ].join('\n');

  fs.writeFileSync(credPath, credContent, 'utf8');
  console.log(`\n🔒 Đã lưu danh sách ${report.length} tài khoản Staging vào .env.staging.credentials (gitignored).`);
}

async function main() {
  console.log('============================================================');
  console.log('🚀 GÓC POS — BOOTSTRAP MÔI TRƯỜNG TEST / STAGING');
  console.log('============================================================');

  const stagingCfg = loadEnvByMode('staging');
  const prodCfg = loadEnvByMode('production');

  const targetUrl = stagingCfg.env.VITE_SUPABASE_URL;
  const targetServiceKey = stagingCfg.env.SUPABASE_SERVICE_ROLE_KEY;
  const defaultPassword = stagingCfg.env.STAGING_DEFAULT_PASSWORD || '123456';

  if (isPlaceholderValue(targetUrl) || isPlaceholderValue(targetServiceKey)) {
    fail(
      'Chưa điền đủ VITE_SUPABASE_URL và SUPABASE_SERVICE_ROLE_KEY trong .env.staging.local.\n' +
      '   Hãy tạo Supabase Project mới, điền key vào .env.staging.local rồi chạy lại lệnh này.'
    );
  }

  const targetRef = extractProjectRef(targetUrl);
  const prodUrl = prodCfg.env.VITE_SUPABASE_URL;
  const prodRef = extractProjectRef(prodUrl);

  // HARD SAFETY GUARD: Tuyệt đối không bao giờ ghi vào Production
  if (targetRef === KNOWN_PROD_PROJECT_REF || (prodRef && targetRef === prodRef) || (prodUrl && targetUrl === prodUrl)) {
    fail(
      `CHẶN AN TOÀN: VITE_SUPABASE_URL trong .env.staging.local (${targetUrl}) đang TRÙNG với Production!\n` +
      '   Tuyệt đối không chạy bootstrap lên DB Production.'
    );
  }

  console.log(`- Target Staging Project : ${targetRef} (${targetUrl})`);
  console.log(`- Source Prod (Read-Only): ${prodRef || 'không cấu hình (sẽ dùng danh sách 9 tài khoản chuẩn)'}`);

  const targetAdmin = createClient(targetUrl, targetServiceKey, {
    auth: { autoRefreshToken: false, persistSession: false }
  });

  console.log('\n[1/3] Kiểm tra Schema trên Staging Project...');
  const missingTables = await verifyTargetSchema(targetAdmin);
  if (missingTables.length > 0) {
    fail(
      `Project Staging chưa có đủ bảng Schema (thiếu: ${missingTables.join(', ')}).\n` +
      '   Bước cần làm:\n' +
      '   1) Chạy: npm run env:schema:staging (để xuất file supabase/staging_full_schema.sql)\n' +
      `   2) Mở https://supabase.com/dashboard/project/${targetRef}/sql/new, dán file đó và nhấn Run\n` +
      '   3) Chạy lại: npm run env:bootstrap:test'
    );
  }
  console.log('  ✅ Đầy đủ các bảng lõi trên Staging Project.');

  const prodKey = prodCfg.env.VITE_SUPABASE_PUBLISHABLE_KEY || prodCfg.env.VITE_SUPABASE_ANON_KEY;
  const sourceClient =
    !isPlaceholderValue(prodUrl) && !isPlaceholderValue(prodKey)
      ? createClient(prodUrl, prodKey, { auth: { persistSession: false } })
      : null;

  if (sourceClient) {
    await cloneBaselineData(sourceClient, targetAdmin);
  } else {
    console.log('\n[2/3] Bỏ qua clone dữ liệu nền vì .env chưa có kết nối Production.');
  }

  await syncStagingAccounts(sourceClient, targetAdmin, defaultPassword);

  console.log('\n============================================================');
  console.log('🎉 HOÀN TẤT BOOTSTRAP MÔI TRƯỜNG TEST / STAGING!');
  console.log('   - Kiểm tra kết nối : npm run env:verify:test');
  console.log('   - Chạy app Staging : npm run dev:test  (http://localhost:3001)');
  console.log('============================================================');
}

main().catch((err) => fail(err.message || String(err)));
