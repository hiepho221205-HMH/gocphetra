/**
 * Pure domain engine cho Chấm công & Tính lương Nhân viên — GÓC Coffee POS
 * Không phụ thuộc React/DOM/Supabase để đảm bảo kiểm thử 100% deterministic.
 */

export const PAY_TYPES = {
  HOURLY: 'hourly',
  PER_SHIFT: 'per_shift',
  MONTHLY: 'monthly'
};

export const PAY_TYPE_LABELS = {
  hourly: 'Theo giờ',
  per_shift: 'Theo ca',
  monthly: 'Theo tháng'
};

export const PAY_TYPE_UNITS = {
  hourly: 'đ/giờ',
  per_shift: 'đ/ca',
  monthly: 'đ/tháng'
};

export const ATTENDANCE_STATUS = {
  OPEN: 'open',
  COMPLETED: 'completed',
  MISSING_CHECKOUT: 'missing_checkout',
  ADJUSTED: 'adjusted'
};

const VALID_PAYABLE_STATUSES = new Set([
  ATTENDANCE_STATUS.COMPLETED,
  ATTENDANCE_STATUS.ADJUSTED
]);

/**
 * Chuẩn hóa số không âm an toàn
 */
export function toNonNegativeNumber(value, fallback = 0) {
  const num = Number(value);
  if (!Number.isFinite(num) || num < 0) return fallback;
  return Math.round(num);
}

/**
 * Tính chính xác số phút làm việc giữa thời điểm vào ca và tan ca.
 * Trả về 0 nếu thiếu mốc giờ hoặc clockOutAt < clockInAt.
 */
export function calculateWorkedMinutes(clockInAt, clockOutAt) {
  if (!clockInAt || !clockOutAt) return 0;
  const startMs = new Date(clockInAt).getTime();
  const endMs = new Date(clockOutAt).getTime();
  if (!Number.isFinite(startMs) || !Number.isFinite(endMs) || endMs <= startMs) {
    return 0;
  }
  return Math.floor((endMs - startMs) / 60000);
}

/**
 * Định dạng số phút sang chuỗi hiển thị ngắn gọn tiếng Việt (VD: 495 -> "8g 15p")
 */
export function formatDurationMinutes(totalMinutes) {
  const safe = Math.max(0, Math.floor(Number(totalMinutes) || 0));
  const hours = Math.floor(safe / 60);
  const minutes = safe % 60;
  if (hours === 0) return `${minutes}p`;
  return `${hours}g ${String(minutes).padStart(2, '0')}p`;
}

/**
 * Xác định xem ca đang mở (status='open') có phải bị quên tan ca từ ngày hôm trước không
 * @param {object} log - Bản ghi chấm công có status và workDate ('YYYY-MM-DD')
 * @param {string} todayDateStr - Ngày hiện tại ('YYYY-MM-DD' theo giờ VN)
 */
export function detectStaleOpenShift(log, todayDateStr) {
  if (!log || log.status !== ATTENDANCE_STATUS.OPEN) return false;
  if (!log.workDate || !todayDateStr) return false;
  return String(log.workDate) < String(todayDateStr);
}

/**
 * Tính lương gộp theo loại lương & công hợp lệ
 */
function calculateGrossSalary({ payType, baseRate, validMinutes, validShifts, workedDays, standardMonthlyDays }) {
  if (baseRate <= 0) return 0;

  if (payType === PAY_TYPES.PER_SHIFT) {
    return Math.round(validShifts * baseRate);
  }

  if (payType === PAY_TYPES.MONTHLY) {
    const stdDays = Math.max(1, Math.floor(Number(standardMonthlyDays) || 26));
    if (workedDays <= 0) return 0;
    const ratio = Math.min(workedDays / stdDays, 1.5);
    return Math.round(ratio * baseRate);
  }

  // Mặc định: tính chính xác theo phút thực tế (hourly)
  return Math.round((validMinutes / 60) * baseRate);
}

/**
 * Tính bảng lương chi tiết cho một nhân viên trong một kỳ
 */
export function computeEmployeePayroll({
  logs = [],
  compensation = {},
  adjustment = {}
} = {}) {
  const payType = Object.values(PAY_TYPES).includes(compensation?.payType)
    ? compensation.payType
    : PAY_TYPES.HOURLY;
  const baseRate = toNonNegativeNumber(compensation?.baseRate, 0);
  const standardMonthlyDays = Math.max(1, Math.floor(Number(compensation?.standardMonthlyDays) || 26));

  let validShifts = 0;
  let validMinutes = 0;
  let openShiftCount = 0;
  let missingCheckoutCount = 0;
  const workedDateSet = new Set();

  for (const log of logs) {
    if (!log) continue;
    if (log.status === ATTENDANCE_STATUS.OPEN) {
      openShiftCount += 1;
      continue;
    }
    if (log.status === ATTENDANCE_STATUS.MISSING_CHECKOUT) {
      missingCheckoutCount += 1;
      continue;
    }
    if (!VALID_PAYABLE_STATUSES.has(log.status)) continue;

    validShifts += 1;
    const minutes = Number.isFinite(Number(log.workedMinutes)) && Number(log.workedMinutes) > 0
      ? Math.floor(Number(log.workedMinutes))
      : calculateWorkedMinutes(log.clockInAt, log.clockOutAt);
    validMinutes += minutes;

    if (log.workDate) {
      workedDateSet.add(log.workDate);
    }
  }

  const workedDays = workedDateSet.size || validShifts;
  const grossSalary = calculateGrossSalary({
    payType,
    baseRate,
    validMinutes,
    validShifts,
    workedDays,
    standardMonthlyDays
  });

  const bonusAmount = toNonNegativeNumber(adjustment?.bonusAmount, 0);
  const deductionAmount = toNonNegativeNumber(adjustment?.deductionAmount, 0);
  const advanceAmount = toNonNegativeNumber(adjustment?.advanceAmount, 0);

  const rawNetSalary = grossSalary + bonusAmount - deductionAmount - advanceAmount;
  const netSalary = Math.max(0, rawNetSalary);

  return {
    payType,
    baseRate,
    standardMonthlyDays,
    totalLogs: logs.length,
    validShifts,
    validMinutes,
    workedDays,
    openShiftCount,
    missingCheckoutCount,
    grossSalary,
    bonusAmount,
    deductionAmount,
    advanceAmount,
    rawNetSalary,
    netSalary,
    isClampedToZero: rawNetSalary < 0
  };
}

/**
 * Tổng hợp KPI tài chính & công từ danh sách payroll rows của toàn quán
 */
export function summarizePayrollTotals(rows = []) {
  let totalNetSalary = 0;
  let totalUnpaidSalary = 0;
  let totalPaidSalary = 0;
  let totalValidMinutes = 0;
  let totalMissingCheckout = 0;
  let paidCount = 0;
  let unpaidCount = 0;

  for (const row of rows) {
    if (!row) continue;
    const net = toNonNegativeNumber(row.netSalary, 0);
    totalNetSalary += net;
    totalValidMinutes += Math.max(0, Math.floor(Number(row.validMinutes) || 0));
    totalMissingCheckout += Math.max(0, Math.floor(Number(row.missingCheckoutCount) || 0));

    if (row.paymentStatus === 'paid') {
      totalPaidSalary += net;
      paidCount += 1;
    } else {
      totalUnpaidSalary += net;
      unpaidCount += 1;
    }
  }

  return {
    totalNetSalary,
    totalUnpaidSalary,
    totalPaidSalary,
    totalValidMinutes,
    totalMissingCheckout,
    paidCount,
    unpaidCount
  };
}
