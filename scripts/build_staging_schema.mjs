#!/usr/bin/env node
import fs from 'fs';
import path from 'path';

const migrationsDir = path.resolve('supabase/migrations');
const outputPath = path.resolve('supabase/staging_full_schema.sql');

const files = fs
  .readdirSync(migrationsDir)
  .filter((f) => f.endsWith('.sql') && !f.toLowerCase().includes('rollback'))
  .sort();

const header = [
  '-- ==============================================================================',
  '-- GÓC Coffee POS — Full Staging Database Schema Bootstrap',
  `-- Generated automatically from ${files.length} migrations in supabase/migrations/`,
  `-- Generated at: ${new Date().toISOString()}`,
  '-- Usage: Paste into Supabase Dashboard (Staging Project) -> SQL Editor -> Run',
  '-- Note: Nếu lần chạy trước bị lỗi giữa chừng trên project Staging mới, chạy trước:',
  '--   DROP SCHEMA public CASCADE; CREATE SCHEMA public; GRANT ALL ON SCHEMA public TO postgres, anon, authenticated, service_role;',
  '-- ==============================================================================',
  ''
].join('\n');

function normalizeStagingSql(file, sql) {
  // 20261021000000 & 20261021200000 định nghĩa get_current_user_role() RETURNS public.app_role,
  // còn 20261026000000 đổi sang RETURNS TEXT gây lỗi 42P13 nếu chạy nối tiếp.
  // Chuẩn hóa thống nhất về RETURNS TEXT ngay từ đầu để chạy 1 lần sạch sẽ.
  if (
    file === '20261021000000_rbac_roles_rls_and_audit.sql' ||
    file === '20261021200000_consolidated_auth_rbac_and_pos.sql'
  ) {
    return sql
      .replace(
        /CREATE OR REPLACE FUNCTION public\.get_current_user_role\(\)\s*RETURNS public\.app_role/g,
        'CREATE OR REPLACE FUNCTION public.get_current_user_role()\nRETURNS TEXT'
      )
      .replace(/v_role public\.app_role;/g, 'v_role TEXT;')
      .replace(/RETURN 'staff'::public\.app_role;/g, "RETURN 'staff';")
      .replace(/RETURN COALESCE\(v_role, 'staff'::public\.app_role\);/g, "RETURN COALESCE(v_role, 'staff');")
      .replace(/public\.get_current_user_role\(\) = 'admin'::public\.app_role/g, "public.get_current_user_role() = 'admin'")
      .replace(
        /public\.get_current_user_role\(\) IN \('admin'::public\.app_role, 'manager'::public\.app_role\)/g,
        "public.get_current_user_role() IN ('admin', 'manager')"
      );
  }
  return sql;
}

const body = files
  .map((file) => {
    const rawSql = fs.readFileSync(path.join(migrationsDir, file), 'utf8').trim();
    const sql = normalizeStagingSql(file, rawSql);
    return [
      `-- ------------------------------------------------------------------------------`,
      `-- MIGRATION: ${file}`,
      `-- ------------------------------------------------------------------------------`,
      sql,
      ''
    ].join('\n');
  })
  .join('\n');

const grantsFooter = [
  '-- ------------------------------------------------------------------------------',
  '-- POST-MIGRATION GRANTS FOR SUPABASE API ROLES (anon, authenticated, service_role)',
  '-- ------------------------------------------------------------------------------',
  'GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;',
  'GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;',
  'GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;',
  'GRANT ALL ON ALL ROUTINES IN SCHEMA public TO service_role;',
  'GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO anon, authenticated;',
  'GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated;',
  'REVOKE ALL ON TABLE public.security_admin_credential_nonces FROM PUBLIC, anon, authenticated;',
  'REVOKE ALL ON TABLE public.security_rate_limits FROM PUBLIC, anon, authenticated;',
  'REVOKE ALL ON TABLE public.security_idempotency_keys FROM PUBLIC, anon, authenticated;',
  ''
].join('\n');

fs.writeFileSync(outputPath, `${header}\n${body}\n${grantsFooter}`, 'utf8');
console.log(`✅ Đã tạo file schema tổng hợp cho Staging: supabase/staging_full_schema.sql (${files.length} migrations)`);
