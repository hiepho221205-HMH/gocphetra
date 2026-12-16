import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  calculateWorkedMinutes,
  formatDurationMinutes,
  detectStaleOpenShift,
  computeEmployeePayroll,
  summarizePayrollTotals,
  PAY_TYPE_LABELS
} from '../src/utils/payrollEngine.js';

describe('Attendance & Payroll Engine (Pure Domain Logic)', () => {
  it('tính chính xác số phút làm việc giữa clockInAt và clockOutAt (kể cả qua nửa đêm)', () => {
    assert.equal(
      calculateWorkedMinutes('2026-12-16T06:30:00+07:00', '2026-12-16T14:35:00+07:00'),
      485
    );
    // Ca đêm qua nửa đêm: 22:00 -> 02:15 hôm sau = 255 phút
    assert.equal(
      calculateWorkedMinutes('2026-12-16T22:00:00+07:00', '2026-12-17T02:15:00+07:00'),
      255
    );
    // Không hợp lệ hoặc giờ ra nhỏ hơn giờ vào -> 0
    assert.equal(
      calculateWorkedMinutes('2026-12-16T14:00:00+07:00', '2026-12-16T13:00:00+07:00'),
      0
    );
    assert.equal(calculateWorkedMinutes('2026-12-16T06:30:00+07:00', null), 0);
  });

  it('định dạng thời lượng phút sang chuỗi giờ phút tiếng Việt', () => {
    assert.equal(formatDurationMinutes(0), '0p');
    assert.equal(formatDurationMinutes(45), '45p');
    assert.equal(formatDurationMinutes(480), '8g 00p');
    assert.equal(formatDurationMinutes(495), '8g 15p');
  });

  it('nhận diện ca open bị quên tan ca từ ngày trước (Asia/Ho_Chi_Minh)', () => {
    assert.equal(
      detectStaleOpenShift({ status: 'open', workDate: '2026-12-15' }, '2026-12-16'),
      true
    );
    assert.equal(
      detectStaleOpenShift({ status: 'open', workDate: '2026-12-16' }, '2026-12-16'),
      false
    );
    assert.equal(
      detectStaleOpenShift({ status: 'completed', workDate: '2026-12-15' }, '2026-12-16'),
      false
    );
  });

  it('tính lương Theo giờ (hourly) chính xác theo phút thực tế và loại trừ ca missing_checkout', () => {
    const logs = [
      {
        id: 'l1',
        workDate: '2026-12-10',
        clockInAt: '2026-12-10T06:30:00+07:00',
        clockOutAt: '2026-12-10T14:30:00+07:00',
        workedMinutes: 480,
        status: 'completed'
      },
      {
        id: 'l2',
        workDate: '2026-12-11',
        clockInAt: '2026-12-11T06:30:00+07:00',
        clockOutAt: '2026-12-11T11:00:00+07:00',
        workedMinutes: 270, // 4.5 giờ
        status: 'adjusted'
      },
      {
        id: 'l3',
        workDate: '2026-12-12',
        clockInAt: '2026-12-12T14:00:00+07:00',
        clockOutAt: null,
        workedMinutes: 0,
        status: 'missing_checkout'
      }
    ];

    const res = computeEmployeePayroll({
      logs,
      compensation: { payType: 'hourly', baseRate: 30000 },
      adjustment: { bonusAmount: 100000, deductionAmount: 25000, advanceAmount: 50000 }
    });

    // 750 phút = 12.5 giờ * 30.000 = 375.000đ
    assert.equal(res.validShifts, 2);
    assert.equal(res.validMinutes, 750);
    assert.equal(res.missingCheckoutCount, 1);
    assert.equal(res.grossSalary, 375000);
    // 375.000 + 100.000 - 25.000 - 50.000 = 400.000đ
    assert.equal(res.netSalary, 400000);
    assert.equal(res.isClampedToZero, false);
  });

  it('tính lương Theo ca (per_shift) chỉ đếm ca completed/adjusted', () => {
    const logs = [
      { id: 's1', workedMinutes: 480, status: 'completed' },
      { id: 's2', workedMinutes: 470, status: 'adjusted' },
      { id: 's3', workedMinutes: 0, status: 'open' },
      { id: 's4', workedMinutes: 0, status: 'missing_checkout' }
    ];

    const res = computeEmployeePayroll({
      logs,
      compensation: { payType: 'per_shift', baseRate: 220000 }
    });

    assert.equal(res.validShifts, 2);
    assert.equal(res.openShiftCount, 1);
    assert.equal(res.missingCheckoutCount, 1);
    assert.equal(res.grossSalary, 440000);
    assert.equal(res.netSalary, 440000);
  });

  it('tính lương Theo tháng (monthly) theo ngày công thực tế hoặc đủ tháng chuẩn', () => {
    const logs = [
      { id: 'm1', workDate: '2026-12-01', workedMinutes: 480, status: 'completed' },
      { id: 'm2', workDate: '2026-12-01', workedMinutes: 240, status: 'completed' }, // cùng ngày -> 1 ngày công
      { id: 'm3', workDate: '2026-12-02', workedMinutes: 480, status: 'adjusted' }
    ];

    const res = computeEmployeePayroll({
      logs,
      compensation: { payType: 'monthly', baseRate: 7800000, standardMonthlyDays: 26 }
    });

    // 2 ngày công khác nhau / 26 * 7.800.000 = 600.000đ
    assert.equal(res.workedDays, 2);
    assert.equal(res.grossSalary, 600000);
    assert.equal(res.netSalary, 600000);
  });

  it('kẹp netSalary >= 0 và bật cờ cảnh báo khi phạt + tạm ứng vượt lương gộp', () => {
    const res = computeEmployeePayroll({
      logs: [{ id: 'c1', workedMinutes: 60, status: 'completed' }],
      compensation: { payType: 'hourly', baseRate: 30000 },
      adjustment: { bonusAmount: 0, deductionAmount: 20000, advanceAmount: 50000 }
    });

    assert.equal(res.grossSalary, 30000);
    assert.equal(res.rawNetSalary, -40000);
    assert.equal(res.netSalary, 0);
    assert.equal(res.isClampedToZero, true);
  });

  it('tổng hợp đúng KPI toàn quán từ danh sách payroll rows', () => {
    const summary = summarizePayrollTotals([
      { netSalary: 400000, validMinutes: 750, missingCheckoutCount: 1, paymentStatus: 'unpaid' },
      { netSalary: 600000, validMinutes: 960, missingCheckoutCount: 0, paymentStatus: 'paid' }
    ]);

    assert.equal(summary.totalNetSalary, 1000000);
    assert.equal(summary.totalUnpaidSalary, 400000);
    assert.equal(summary.totalPaidSalary, 600000);
    assert.equal(summary.totalValidMinutes, 1710);
    assert.equal(summary.totalMissingCheckout, 1);
    assert.equal(PAY_TYPE_LABELS.hourly, 'Theo giờ');
    assert.equal(PAY_TYPE_LABELS.per_shift, 'Theo ca');
    assert.equal(PAY_TYPE_LABELS.monthly, 'Theo tháng');
  });
});
