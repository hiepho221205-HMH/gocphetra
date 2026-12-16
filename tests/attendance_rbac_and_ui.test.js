import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { getTabFromRoute, parseRouteFromLocation } from '../src/utils/router.js';
import { isMissingMigrationError } from '../src/lib/attendanceApi.js';

describe('Attendance & Payroll RBAC, Zero-Salary-Leak & Integration Contracts', () => {
  const migrationSql = fs.readFileSync(
    path.resolve('supabase/migrations/20261216000000_attendance_and_payroll.sql'),
    'utf8'
  );
  const myAttendanceCode = fs.readFileSync(
    path.resolve('src/components/attendance/MyAttendanceModal.jsx'),
    'utf8'
  );
  const useAttendanceCode = fs.readFileSync(
    path.resolve('src/hooks/useAttendance.js'),
    'utf8'
  );
  const pageHeaderCode = fs.readFileSync(
    path.resolve('src/components/common/PageHeader.jsx'),
    'utf8'
  );
  const managementViewCode = fs.readFileSync(
    path.resolve('src/components/management/ManagementProfileView.jsx'),
    'utf8'
  );
  const adminPayrollViewCode = fs.readFileSync(
    path.resolve('src/components/attendance/AttendancePayrollView.jsx'),
    'utf8'
  );
  const posContextCode = fs.readFileSync(
    path.resolve('src/store/PosContext.jsx'),
    'utf8'
  );
  const attendanceApiCode = fs.readFileSync(
    path.resolve('src/lib/attendanceApi.js'),
    'utf8'
  );
  const promptBannerCode = fs.readFileSync(
    path.resolve('src/components/attendance/AttendancePromptBanner.jsx'),
    'utf8'
  );

  it('1. Migration SQL định nghĩa đủ 4 bảng, bật RLS và RPC dùng giờ server NOW()', () => {
    assert.ok(migrationSql.includes('CREATE TABLE IF NOT EXISTS public.attendance_logs'));
    assert.ok(migrationSql.includes('CREATE TABLE IF NOT EXISTS public.staff_compensation'));
    assert.ok(migrationSql.includes('CREATE TABLE IF NOT EXISTS public.payroll_periods'));
    assert.ok(migrationSql.includes('CREATE TABLE IF NOT EXISTS public.payroll_items'));

    assert.ok(migrationSql.includes('ALTER TABLE public.attendance_logs ENABLE ROW LEVEL SECURITY'));
    assert.ok(migrationSql.includes('ALTER TABLE public.staff_compensation ENABLE ROW LEVEL SECURITY'));
    assert.ok(migrationSql.includes('ALTER TABLE public.payroll_periods ENABLE ROW LEVEL SECURITY'));
    assert.ok(migrationSql.includes('ALTER TABLE public.payroll_items ENABLE ROW LEVEL SECURITY'));

    assert.ok(migrationSql.includes('CREATE OR REPLACE FUNCTION public.safe_log_attendance_audit'));
    assert.ok(migrationSql.includes('CREATE OR REPLACE FUNCTION public.clock_in_shift'));
    assert.ok(migrationSql.includes('CREATE OR REPLACE FUNCTION public.clock_out_shift'));
    assert.ok(migrationSql.includes('CREATE OR REPLACE FUNCTION public.admin_adjust_attendance'));
    assert.ok(migrationSql.includes('v_now TIMESTAMPTZ := NOW()'));
    assert.ok(migrationSql.includes("NOTIFY pgrst, 'reload schema'"));
  });

  it('6. Nhận diện đúng lỗi thiếu bảng/RPC trên PostgREST schema cache (PGRST202/PGRST205)', () => {
    assert.equal(
      isMissingMigrationError({
        code: 'PGRST202',
        message: 'Could not find the function public.clock_in_shift(p_note) in the schema cache'
      }),
      true
    );
    assert.equal(
      isMissingMigrationError({
        code: 'PGRST205',
        message: "Could not find the table 'public.attendance_logs' in the schema cache"
      }),
      true
    );
    assert.equal(
      isMissingMigrationError({ code: '23505', message: 'duplicate key value' }),
      false
    );
  });

  it('2. Zero-Salary-Leak: UI & Hook chấm công nhân viên tuyệt đối không lộ dữ liệu tiền lương', () => {
    for (const forbidden of ['formatVND', 'staff_compensation', 'payroll_items', 'baseRate', 'netSalary', 'grossSalary']) {
      assert.equal(
        myAttendanceCode.includes(forbidden),
        false,
        `MyAttendanceModal không được chứa '${forbidden}'`
      );
      assert.equal(
        useAttendanceCode.includes(forbidden),
        false,
        `useAttendance không được chứa '${forbidden}'`
      );
    }
    assert.ok(myAttendanceCode.includes('export function buildMonthCalendarGrid'));
    assert.ok(myAttendanceCode.includes('data-testid="my-attendance-calendar-grid"'));
    assert.ok(myAttendanceCode.includes('data-testid="selected-day-detail-card"'));
    assert.ok(myAttendanceCode.includes('Xác nhận Tan ca'));
  });

  it('3. Staff/Barista có nút Vào ca -> Tan ca nhanh kèm xác nhận 1 chạm trên PageHeader', () => {
    assert.ok(pageHeaderCode.includes('data-testid="header-attendance-pill"'));
    assert.ok(pageHeaderCode.includes('data-testid="header-shift-confirm-modal"'));
    assert.ok(pageHeaderCode.includes('data-testid="header-open-calendar-btn"'));
    assert.ok(pageHeaderCode.includes('<span>Tan ca</span>'));
    assert.ok(pageHeaderCode.includes('<span>Vào ca</span>'));
    assert.ok(pageHeaderCode.includes('data-testid="profile-menu-attendance-btn"'));
    assert.ok(pageHeaderCode.includes('Chấm công của tôi'));
  });

  it('4. RBAC Guard: Chỉ Admin & Manager được xem/quản lý Bảng lương & duyệt công', () => {
    assert.ok(posContextCode.includes("canManageAttendance: ['admin', 'manager'].includes(currentRole)"));
    assert.ok(posContextCode.includes("canViewPayroll: ['admin', 'manager'].includes(currentRole)"));
    assert.ok(managementViewCode.includes("currentRoute.startsWith('/attendance')"));
    assert.ok(managementViewCode.includes('(!canViewPayroll || !canManageAttendance)'));
    assert.ok(adminPayrollViewCode.includes('if (!isAllowed)'));
    assert.ok(adminPayrollViewCode.includes('<AccessDeniedView'));
  });

  it('5. Router ánh xạ chính xác /attendance và /payroll sang tab settings', () => {
    assert.equal(getTabFromRoute('/attendance'), 'settings');
    assert.equal(getTabFromRoute('/payroll'), 'settings');
    assert.equal(parseRouteFromLocation({ hash: '#/attendance' }).path, '/attendance');
    assert.equal(parseRouteFromLocation({ pathname: '/payroll' }).path, '/payroll');
  });

  it('7. Admin & Manager không chấm công; chỉ Staff & Barista thấy UI chấm công và nằm trong Bảng lương', () => {
    assert.ok(useAttendanceCode.includes("export const ATTENDANCE_ELIGIBLE_ROLES = ['staff', 'barista']"));
    assert.ok(useAttendanceCode.includes('const isAttendanceEligible = ATTENDANCE_ELIGIBLE_ROLES.includes(currentRole)'));
    assert.ok(pageHeaderCode.includes('{isAttendanceEligible && ('));
    assert.ok(promptBannerCode.includes('!isAttendanceEligible'));
    assert.ok(adminPayrollViewCode.includes('ATTENDANCE_ELIGIBLE_ROLES.includes(s.role)'));
    assert.ok(adminPayrollViewCode.includes('<EditCompensationModal'));
  });

  it('8. Không gọi .catch() trực tiếp trên Supabase PostgrestFilterBuilder và bảo toàn vai trò barista', () => {
    assert.equal(/\.rpc\([^)]*\)\s*\.catch\(/.test(attendanceApiCode), false, 'Không được gọi .catch() trực tiếp trên supabase.rpc()');
    assert.equal(/\.from\([^)]*\)[;\n\r\s\S]{0,80}\.catch\(/.test(attendanceApiCode), false, 'Không được gọi .catch() trực tiếp trên supabase.from()');
    assert.ok(posContextCode.includes("['manager', 'staff', 'barista'].includes(role)"));
  });

  it('9. Admin/Manager AttendancePayrollView dùng lịch tháng Pocket Cal tối giản, bỏ tag lọc tên, KPI & bộ lọc ngày thừa', () => {
    assert.ok(adminPayrollViewCode.includes('buildMonthCalendarGrid'));
    assert.ok(adminPayrollViewCode.includes('data-testid="admin-attendance-calendar-grid"'));
    assert.equal(adminPayrollViewCode.includes('data-testid="staff-filter-tags"'), false, 'Đã lược bỏ các thẻ lọc tên không cần thiết dưới lịch');
    assert.ok(adminPayrollViewCode.includes('data-testid="admin-selected-day-details"'));
    assert.equal(adminPayrollViewCode.includes('type="date"'), false, 'Đã lược bỏ ô chọn Từ ngày / Đến ngày rườm rà');
    assert.equal(adminPayrollViewCode.includes('Đang trong ca'), false, 'Đã lược bỏ thẻ KPI trạng thái hoạt động');
  });
});
