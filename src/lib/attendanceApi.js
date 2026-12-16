import { supabase, isSupabaseConfigured } from './supabase.js';
import { scopeStorageKey } from './env.js';
import {
  ATTENDANCE_STATUS,
  PAY_TYPES,
  calculateWorkedMinutes,
  toNonNegativeNumber
} from '../utils/payrollEngine.js';
import { getVietnamTodayString, getVietnamDateString } from '../utils/dateTime.js';

const LOCAL_KEYS = {
  ATTENDANCE: scopeStorageKey('goc_pos_attendance_logs_v1'),
  COMPENSATION: scopeStorageKey('goc_pos_staff_compensation_v1'),
  PAYROLL_PERIODS: scopeStorageKey('goc_pos_payroll_periods_v1'),
  PAYROLL_ITEMS: scopeStorageKey('goc_pos_payroll_items_v1')
};

function readLocal(key, fallback) {
  try {
    if (typeof localStorage === 'undefined') return fallback;
    const raw = localStorage.getItem(key);
    return raw ? JSON.parse(raw) : fallback;
  } catch {
    return fallback;
  }
}

function writeLocal(key, value) {
  try {
    if (typeof localStorage === 'undefined') return;
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // Bỏ qua lỗi quota trong môi trường hạn chế storage
  }
}

export function mapAttendanceFromDb(row) {
  if (!row || typeof row !== 'object') return null;
  const clockInAt = row.clock_in_at || row.clockInAt || null;
  const clockOutAt = row.clock_out_at || row.clockOutAt || null;
  const workedMinutes = Number.isFinite(Number(row.worked_minutes ?? row.workedMinutes))
    ? Math.max(0, Math.floor(Number(row.worked_minutes ?? row.workedMinutes)))
    : calculateWorkedMinutes(clockInAt, clockOutAt);

  return {
    id: row.id,
    userId: row.user_id || row.userId,
    workDate: row.work_date || row.workDate || getVietnamDateString(clockInAt) || getVietnamTodayString(),
    shiftName: row.shift_name || row.shiftName || 'Ca Sáng (06:30 - 14:30)',
    clockInAt,
    clockOutAt,
    workedMinutes,
    status: row.status || ATTENDANCE_STATUS.OPEN,
    note: row.note || '',
    adjustedBy: row.adjusted_by || row.adjustedBy || null,
    adjustedReason: row.adjusted_reason || row.adjustedReason || '',
    adjustedAt: row.adjusted_at || row.adjustedAt || null,
    createdAt: row.created_at || row.createdAt || clockInAt,
    updatedAt: row.updated_at || row.updatedAt || clockInAt
  };
}

export function mapCompensationFromDb(row) {
  if (!row || typeof row !== 'object') return null;
  const payType = Object.values(PAY_TYPES).includes(row.pay_type || row.payType)
    ? (row.pay_type || row.payType)
    : PAY_TYPES.HOURLY;

  return {
    userId: row.user_id || row.userId,
    payType,
    baseRate: toNonNegativeNumber(row.base_rate ?? row.baseRate, 0),
    standardMonthlyDays: Math.max(1, Math.floor(Number(row.standard_monthly_days ?? row.standardMonthlyDays) || 26)),
    updatedBy: row.updated_by || row.updatedBy || null,
    updatedAt: row.updated_at || row.updatedAt || new Date().toISOString()
  };
}

export function mapPayrollPeriodFromDb(row) {
  if (!row || typeof row !== 'object') return null;
  return {
    id: row.id,
    title: row.title || '',
    startDate: row.start_date || row.startDate,
    endDate: row.end_date || row.endDate,
    status: row.status || 'draft',
    createdBy: row.created_by || row.createdBy || null,
    closedBy: row.closed_by || row.closedBy || null,
    closedAt: row.closed_at || row.closedAt || null,
    createdAt: row.created_at || row.createdAt || new Date().toISOString()
  };
}

export function mapPayrollItemFromDb(row) {
  if (!row || typeof row !== 'object') return null;
  return {
    id: row.id,
    periodId: row.period_id || row.periodId,
    userId: row.user_id || row.userId,
    payType: row.pay_type || row.payType || PAY_TYPES.HOURLY,
    rateSnapshot: toNonNegativeNumber(row.rate_snapshot ?? row.rateSnapshot, 0),
    totalShifts: toNonNegativeNumber(row.total_shifts ?? row.totalShifts, 0),
    totalMinutes: toNonNegativeNumber(row.total_minutes ?? row.totalMinutes, 0),
    grossSalary: toNonNegativeNumber(row.gross_salary ?? row.grossSalary, 0),
    bonusAmount: toNonNegativeNumber(row.bonus_amount ?? row.bonusAmount, 0),
    deductionAmount: toNonNegativeNumber(row.deduction_amount ?? row.deductionAmount, 0),
    advanceAmount: toNonNegativeNumber(row.advance_amount ?? row.advanceAmount, 0),
    netSalary: toNonNegativeNumber(row.net_salary ?? row.netSalary, 0),
    paymentStatus: row.payment_status || row.paymentStatus || 'unpaid',
    paidAt: row.paid_at || row.paidAt || null,
    paidBy: row.paid_by || row.paidBy || null,
    note: row.note || ''
  };
}

export function isMissingMigrationError(error) {
  if (!error) return false;
  const code = String(error.code || '');
  const msg = String(error.message || '').toLowerCase();
  return (
    code === '42P01' ||
    code === '42883' ||
    code === 'PGRST202' ||
    code === 'PGRST205' ||
    msg.includes('does not exist') ||
    msg.includes('could not find the table') ||
    msg.includes('could not find the function') ||
    msg.includes('schema cache')
  );
}

function buildMissingMigrationError() {
  return new Error(
    'Hệ thống Chấm công chưa được kích hoạt trên Supabase (thiếu bảng hoặc hàm RPC). Vui lòng chạy file supabase/migrations/20261216000000_attendance_and_payroll.sql trong Supabase SQL Editor.'
  );
}

function throwMappedRpcError(error, fallbackMessage) {
  if (isMissingMigrationError(error)) throw buildMissingMigrationError();
  throw new Error(error?.message || fallbackMessage);
}

/**
 * Tải lịch sử chấm công cá nhân của chính nhân viên hiện tại
 * Tuyệt đối không truy vấn bảng lương (staff_compensation / payroll_items).
 */
export async function fetchMyAttendanceLogs({ userId, startDate, endDate } = {}) {
  if (!userId) return [];

  if (!isSupabaseConfigured || !supabase) {
    const logs = readLocal(LOCAL_KEYS.ATTENDANCE, []);
    return logs
      .map(mapAttendanceFromDb)
      .filter((log) => {
        if (!log || log.userId !== userId) return false;
        if (startDate && log.workDate < startDate) return false;
        if (endDate && log.workDate > endDate) return false;
        return true;
      })
      .sort((a, b) => new Date(b.clockInAt) - new Date(a.clockInAt));
  }

  let query = supabase
    .from('attendance_logs')
    .select('*')
    .eq('user_id', userId)
    .order('clock_in_at', { ascending: false });

  if (startDate) query = query.gte('work_date', startDate);
  if (endDate) query = query.lte('work_date', endDate);

  const { data, error } = await query;
  if (error) {
    if (isMissingMigrationError(error)) return [];
    throw new Error(error.message || 'Không thể tải lịch sử chấm công cá nhân.');
  }

  return (data || []).map(mapAttendanceFromDb).filter(Boolean);
}

/**
 * Tải toàn bộ lịch sử chấm công quán (chỉ Admin/Manager được RLS cho phép)
 */
export async function fetchAllAttendanceLogs({ startDate, endDate } = {}) {
  if (!isSupabaseConfigured || !supabase) {
    const logs = readLocal(LOCAL_KEYS.ATTENDANCE, []);
    return logs
      .map(mapAttendanceFromDb)
      .filter((log) => {
        if (!log) return false;
        if (startDate && log.workDate < startDate) return false;
        if (endDate && log.workDate > endDate) return false;
        return true;
      })
      .sort((a, b) => new Date(b.clockInAt) - new Date(a.clockInAt));
  }

  // Quét đánh dấu ca open quá ngày thành missing_checkout trước khi đọc
  // (PostgrestFilterBuilder không có .catch(), cần bọc try/catch chuẩn)
  try {
    await supabase.rpc('mark_stale_open_shifts');
  } catch {
    // Bỏ qua nếu hàm chưa sẵn sàng hoặc bỏ qua lỗi mềm khi quét nền
  }

  let query = supabase
    .from('attendance_logs')
    .select('*')
    .order('clock_in_at', { ascending: false });

  if (startDate) query = query.gte('work_date', startDate);
  if (endDate) query = query.lte('work_date', endDate);

  const { data, error } = await query;
  if (error) {
    throwMappedRpcError(error, 'Không thể tải bảng chấm công.');
  }

  return (data || []).map(mapAttendanceFromDb).filter(Boolean);
}

/**
 * Chấm công Vào ca dùng giờ Server Supabase (RPC clock_in_shift)
 */
export async function clockInWithServerTime({ userId, shiftName, note = '' } = {}) {
  if (!isSupabaseConfigured || !supabase) {
    const nowIso = new Date().toISOString();
    const today = getVietnamTodayString();
    const logs = readLocal(LOCAL_KEYS.ATTENDANCE, []).map((l) => {
      if (l.userId === userId && l.status === ATTENDANCE_STATUS.OPEN && l.workDate < today) {
        return { ...l, status: ATTENDANCE_STATUS.MISSING_CHECKOUT, updatedAt: nowIso };
      }
      return l;
    });
    const alreadyOpen = logs.find((l) => l.userId === userId && l.status === ATTENDANCE_STATUS.OPEN);
    if (alreadyOpen) {
      throw new Error('Bạn đã chấm công vào ca rồi!');
    }
    const created = {
      id: `att_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`,
      userId,
      workDate: today,
      shiftName: shiftName || 'Ca Sáng (06:30 - 14:30)',
      clockInAt: nowIso,
      clockOutAt: null,
      workedMinutes: 0,
      status: ATTENDANCE_STATUS.OPEN,
      note: String(note || '').trim(),
      createdAt: nowIso,
      updatedAt: nowIso
    };
    writeLocal(LOCAL_KEYS.ATTENDANCE, [created, ...logs]);
    return mapAttendanceFromDb(created);
  }

  const { data, error } = await supabase.rpc('clock_in_shift', {
    p_note: note ? String(note).trim() : null
  });

  if (error) {
    throwMappedRpcError(error, 'Không thể chấm công vào ca.');
  }

  return mapAttendanceFromDb(data);
}

/**
 * Chấm công Tan ca dùng giờ Server Supabase (RPC clock_out_shift)
 */
export async function clockOutWithServerTime({ userId, note = '' } = {}) {
  if (!isSupabaseConfigured || !supabase) {
    const nowIso = new Date().toISOString();
    const logs = readLocal(LOCAL_KEYS.ATTENDANCE, []);
    const idx = logs.findIndex((l) => l.userId === userId && l.status === ATTENDANCE_STATUS.OPEN);
    if (idx < 0) {
      throw new Error('Bạn chưa có ca làm việc nào đang mở để tan ca.');
    }
    const target = logs[idx];
    const workedMinutes = calculateWorkedMinutes(target.clockInAt, nowIso);
    const updated = {
      ...target,
      clockOutAt: nowIso,
      workedMinutes,
      status: ATTENDANCE_STATUS.COMPLETED,
      note: String(note || '').trim() || target.note || '',
      updatedAt: nowIso
    };
    logs[idx] = updated;
    writeLocal(LOCAL_KEYS.ATTENDANCE, logs);
    return mapAttendanceFromDb(updated);
  }

  const { data, error } = await supabase.rpc('clock_out_shift', {
    p_note: note ? String(note).trim() : null
  });

  if (error) {
    throwMappedRpcError(error, 'Không thể chấm công tan ca.');
  }

  return mapAttendanceFromDb(data);
}

/**
 * Admin/Manager bổ sung giờ ra hoặc điều chỉnh bản ghi chấm công (kèm lý do & audit log)
 */
export async function adminAdjustAttendanceLog({ logId, clockInAt, clockOutAt, reason, adminId } = {}) {
  const cleanReason = String(reason || '').trim();
  if (!cleanReason) {
    throw new Error('Vui lòng nhập lý do điều chỉnh giờ chấm công.');
  }
  const minutes = calculateWorkedMinutes(clockInAt, clockOutAt);
  if (minutes <= 0 && new Date(clockOutAt).getTime() <= new Date(clockInAt).getTime()) {
    throw new Error('Giờ tan ca phải lớn hơn giờ vào ca.');
  }

  if (!isSupabaseConfigured || !supabase) {
    const nowIso = new Date().toISOString();
    const logs = readLocal(LOCAL_KEYS.ATTENDANCE, []);
    const idx = logs.findIndex((l) => l.id === logId);
    if (idx < 0) throw new Error('Không tìm thấy bản ghi chấm công.');
    const updated = {
      ...logs[idx],
      clockInAt,
      clockOutAt,
      workDate: getVietnamDateString(clockInAt) || logs[idx].workDate,
      workedMinutes: minutes,
      status: ATTENDANCE_STATUS.ADJUSTED,
      adjustedBy: adminId || null,
      adjustedReason: cleanReason,
      adjustedAt: nowIso,
      updatedAt: nowIso
    };
    logs[idx] = updated;
    writeLocal(LOCAL_KEYS.ATTENDANCE, logs);
    return mapAttendanceFromDb(updated);
  }

  const { data, error } = await supabase.rpc('admin_adjust_attendance', {
    p_log_id: logId,
    p_clock_in: clockInAt,
    p_clock_out: clockOutAt,
    p_reason: cleanReason
  });

  if (error) {
    throwMappedRpcError(error, 'Không thể điều chỉnh bản ghi chấm công.');
  }

  return mapAttendanceFromDb(data);
}

/**
 * Lấy danh sách cấu hình lương từng nhân viên (CHỈ Admin/Manager)
 */
export async function fetchStaffCompensations() {
  if (!isSupabaseConfigured || !supabase) {
    const mapObj = readLocal(LOCAL_KEYS.COMPENSATION, {});
    const result = {};
    Object.values(mapObj).forEach((item) => {
      const mapped = mapCompensationFromDb(item);
      if (mapped?.userId) result[mapped.userId] = mapped;
    });
    return result;
  }

  const { data, error } = await supabase
    .from('staff_compensation')
    .select('*');

  if (error) {
    if (isMissingMigrationError(error)) return {};
    throw new Error(error.message || 'Không thể tải định mức lương nhân viên.');
  }

  const byUserId = {};
  (data || []).forEach((row) => {
    const mapped = mapCompensationFromDb(row);
    if (mapped?.userId) byUserId[mapped.userId] = mapped;
  });
  return byUserId;
}

/**
 * Lưu định mức lương cho 1 nhân viên (CHỈ Admin/Manager)
 */
export async function upsertStaffCompensation({
  userId,
  payType = PAY_TYPES.HOURLY,
  baseRate = 0,
  standardMonthlyDays = 26,
  updatedBy = null
} = {}) {
  if (!userId) throw new Error('Thiếu mã nhân viên để lưu định mức lương.');

  const safePayType = Object.values(PAY_TYPES).includes(payType) ? payType : PAY_TYPES.HOURLY;
  const safeRate = toNonNegativeNumber(baseRate, 0);
  const safeDays = Math.max(1, Math.floor(Number(standardMonthlyDays) || 26));
  const nowIso = new Date().toISOString();

  if (!isSupabaseConfigured || !supabase) {
    const all = readLocal(LOCAL_KEYS.COMPENSATION, {});
    const saved = {
      userId,
      payType: safePayType,
      baseRate: safeRate,
      standardMonthlyDays: safeDays,
      updatedBy,
      updatedAt: nowIso
    };
    all[userId] = saved;
    writeLocal(LOCAL_KEYS.COMPENSATION, all);
    return mapCompensationFromDb(saved);
  }

  const payload = {
    user_id: userId,
    pay_type: safePayType,
    base_rate: safeRate,
    standard_monthly_days: safeDays,
    updated_by: updatedBy,
    updated_at: nowIso
  };

  const { data, error } = await supabase
    .from('staff_compensation')
    .upsert(payload, { onConflict: 'user_id' })
    .select()
    .single();

  if (error) {
    throwMappedRpcError(error, 'Không thể lưu định mức lương.');
  }

  return mapCompensationFromDb(data);
}

/**
 * Tìm hoặc tạo kỳ lương theo khoảng ngày (CHỈ Admin/Manager)
 */
export async function fetchPayrollByRange({ startDate, endDate } = {}) {
  if (!startDate || !endDate) return { period: null, items: {} };

  if (!isSupabaseConfigured || !supabase) {
    const periods = readLocal(LOCAL_KEYS.PAYROLL_PERIODS, []);
    const period = periods.find((p) => p.startDate === startDate && p.endDate === endDate) || null;
    if (!period) return { period: null, items: {} };
    const allItems = readLocal(LOCAL_KEYS.PAYROLL_ITEMS, []);
    const byUser = {};
    allItems
      .filter((it) => it.periodId === period.id)
      .map(mapPayrollItemFromDb)
      .forEach((it) => {
        if (it?.userId) byUser[it.userId] = it;
      });
    return { period: mapPayrollPeriodFromDb(period), items: byUser };
  }

  const { data: periodRow, error: periodError } = await supabase
    .from('payroll_periods')
    .select('*')
    .eq('start_date', startDate)
    .eq('end_date', endDate)
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle();

  if (periodError) {
    if (isMissingMigrationError(periodError)) return { period: null, items: {} };
    throw new Error(periodError.message || 'Không thể tải kỳ lương.');
  }

  if (!periodRow) return { period: null, items: {} };

  const { data: itemRows, error: itemsError } = await supabase
    .from('payroll_items')
    .select('*')
    .eq('period_id', periodRow.id);

  if (itemsError) {
    throw new Error(itemsError.message || 'Không thể tải chi tiết kỳ lương.');
  }

  const byUser = {};
  (itemRows || []).map(mapPayrollItemFromDb).forEach((it) => {
    if (it?.userId) byUser[it.userId] = it;
  });

  return {
    period: mapPayrollPeriodFromDb(periodRow),
    items: byUser
  };
}

/**
 * Lưu điều chỉnh Thưởng / Phạt / Tạm ứng & Đánh dấu Đã trả cho 1 nhân viên trong kỳ (CHỈ Admin/Manager)
 */
export async function savePayrollItemRecord({
  periodTitle,
  startDate,
  endDate,
  existingPeriodId = null,
  item,
  actorId = null
} = {}) {
  const nowIso = new Date().toISOString();

  if (!isSupabaseConfigured || !supabase) {
    const periods = readLocal(LOCAL_KEYS.PAYROLL_PERIODS, []);
    let period = existingPeriodId
      ? periods.find((p) => p.id === existingPeriodId)
      : periods.find((p) => p.startDate === startDate && p.endDate === endDate);

    if (!period) {
      period = {
        id: `payp_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
        title: periodTitle || `Kỳ lương ${startDate} - ${endDate}`,
        startDate,
        endDate,
        status: 'draft',
        createdBy: actorId,
        createdAt: nowIso
      };
      periods.unshift(period);
      writeLocal(LOCAL_KEYS.PAYROLL_PERIODS, periods);
    }

    const items = readLocal(LOCAL_KEYS.PAYROLL_ITEMS, []);
    const idx = items.findIndex((x) => x.periodId === period.id && x.userId === item.userId);
    const saved = {
      id: idx >= 0 ? items[idx].id : `payi_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
      periodId: period.id,
      userId: item.userId,
      payType: item.payType,
      rateSnapshot: toNonNegativeNumber(item.rateSnapshot, 0),
      totalShifts: toNonNegativeNumber(item.totalShifts, 0),
      totalMinutes: toNonNegativeNumber(item.totalMinutes, 0),
      grossSalary: toNonNegativeNumber(item.grossSalary, 0),
      bonusAmount: toNonNegativeNumber(item.bonusAmount, 0),
      deductionAmount: toNonNegativeNumber(item.deductionAmount, 0),
      advanceAmount: toNonNegativeNumber(item.advanceAmount, 0),
      netSalary: toNonNegativeNumber(item.netSalary, 0),
      paymentStatus: item.paymentStatus === 'paid' ? 'paid' : 'unpaid',
      paidAt: item.paymentStatus === 'paid' ? (item.paidAt || nowIso) : null,
      paidBy: item.paymentStatus === 'paid' ? actorId : null,
      note: item.note || ''
    };
    if (idx >= 0) items[idx] = saved;
    else items.push(saved);
    writeLocal(LOCAL_KEYS.PAYROLL_ITEMS, items);
    return { period: mapPayrollPeriodFromDb(period), item: mapPayrollItemFromDb(saved) };
  }

  let periodId = existingPeriodId;
  let periodData = null;

  if (!periodId) {
    const existing = await fetchPayrollByRange({ startDate, endDate });
    if (existing.period) {
      periodId = existing.period.id;
      periodData = existing.period;
    } else {
      const { data: createdPeriod, error: createErr } = await supabase
        .from('payroll_periods')
        .insert({
          title: periodTitle || `Kỳ lương ${startDate} - ${endDate}`,
          start_date: startDate,
          end_date: endDate,
          status: 'draft',
          created_by: actorId
        })
        .select()
        .single();

      if (createErr) {
        throwMappedRpcError(createErr, 'Không thể tạo kỳ lương mới.');
      }
      periodId = createdPeriod.id;
      periodData = mapPayrollPeriodFromDb(createdPeriod);
    }
  }

  const isPaid = item.paymentStatus === 'paid';
  const { data: savedRow, error: itemErr } = await supabase
    .from('payroll_items')
    .upsert(
      {
        period_id: periodId,
        user_id: item.userId,
        pay_type: item.payType,
        rate_snapshot: toNonNegativeNumber(item.rateSnapshot, 0),
        total_shifts: toNonNegativeNumber(item.totalShifts, 0),
        total_minutes: toNonNegativeNumber(item.totalMinutes, 0),
        gross_salary: toNonNegativeNumber(item.grossSalary, 0),
        bonus_amount: toNonNegativeNumber(item.bonusAmount, 0),
        deduction_amount: toNonNegativeNumber(item.deductionAmount, 0),
        advance_amount: toNonNegativeNumber(item.advanceAmount, 0),
        net_salary: toNonNegativeNumber(item.netSalary, 0),
        payment_status: isPaid ? 'paid' : 'unpaid',
        paid_at: isPaid ? (item.paidAt || nowIso) : null,
        paid_by: isPaid ? actorId : null,
        note: item.note || '',
        updated_at: nowIso
      },
      { onConflict: 'period_id,user_id' }
    )
    .select()
    .single();

  if (itemErr) {
    throwMappedRpcError(itemErr, 'Không thể lưu phiếu lương nhân viên.');
  }

  return {
    period: periodData || { id: periodId, startDate, endDate },
    item: mapPayrollItemFromDb(savedRow)
  };
}

/**
 * Chốt kỳ lương (đánh dấu status='closed')
 */
export async function closePayrollPeriod({ periodId, actorId = null } = {}) {
  if (!periodId) throw new Error('Chưa có kỳ lương để chốt.');
  const nowIso = new Date().toISOString();

  if (!isSupabaseConfigured || !supabase) {
    const periods = readLocal(LOCAL_KEYS.PAYROLL_PERIODS, []);
    const idx = periods.findIndex((p) => p.id === periodId);
    if (idx >= 0) {
      periods[idx] = { ...periods[idx], status: 'closed', closedBy: actorId, closedAt: nowIso };
      writeLocal(LOCAL_KEYS.PAYROLL_PERIODS, periods);
      return mapPayrollPeriodFromDb(periods[idx]);
    }
    return null;
  }

  const { data, error } = await supabase
    .from('payroll_periods')
    .update({
      status: 'closed',
      closed_by: actorId,
      closed_at: nowIso,
      updated_at: nowIso
    })
    .eq('id', periodId)
    .select()
    .single();

  if (error) throw new Error(error.message || 'Không thể chốt kỳ lương.');
  return mapPayrollPeriodFromDb(data);
}
