import React, { useState, useEffect, useMemo, useCallback } from 'react';
import {
  ArrowLeft,
  ChevronLeft,
  ChevronRight,
  Clock,
  Banknote,
  RefreshCw,
  Edit3,
  CheckCircle2,
  Lock,
  Users,
  AlertTriangle
} from 'lucide-react';
import { usePos } from '../../store/PosContext';
import AccessDeniedView from '../common/AccessDeniedView';
import AdjustAttendanceModal from './AdjustAttendanceModal';
import EditCompensationModal from './EditCompensationModal';
import PayrollSummaryCard from './PayrollSummaryCard';
import { buildMonthCalendarGrid } from './MyAttendanceModal';
import {
  fetchAllAttendanceLogs,
  fetchStaffCompensations,
  fetchPayrollByRange,
  adminAdjustAttendanceLog,
  upsertStaffCompensation,
  savePayrollItemRecord,
  closePayrollPeriod
} from '../../lib/attendanceApi';
import { ATTENDANCE_ELIGIBLE_ROLES } from '../../hooks/useAttendance';
import {
  ATTENDANCE_STATUS,
  computeEmployeePayroll,
  summarizePayrollTotals,
  formatDurationMinutes
} from '../../utils/payrollEngine';
import { formatVND } from '../../utils/currency';
import {
  VIETNAM_TIMEZONE,
  getVietnamTodayString,
  formatShortDate
} from '../../utils/dateTime';
import { triggerHaptic } from '../../utils/haptics';

const WEEKDAY_HEADERS = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

function getMonthBounds(year, month) {
  const startDate = `${year}-${String(month).padStart(2, '0')}-01`;
  const lastDay = new Date(year, month, 0).getDate();
  const endDate = `${year}-${String(month).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}`;
  return { startDate, endDate };
}

function formatTimeHM(isoString) {
  if (!isoString) return '--:--';
  const d = new Date(isoString);
  if (Number.isNaN(d.getTime())) return '--:--';
  return new Intl.DateTimeFormat('vi-VN', {
    timeZone: VIETNAM_TIMEZONE,
    hour: '2-digit',
    minute: '2-digit',
    hour12: false
  }).format(d);
}

function getShortShiftName(shiftName) {
  if (!shiftName) return 'Ca làm';
  return String(shiftName).split('(')[0].trim() || shiftName;
}

/**
 * Trung tâm Quản lý Chấm công & Bảng lương tối giản kiểu Pocket Cal — CHỈ dành cho Admin & Manager.
 */
export default function AttendancePayrollView({ onBack, initialTab = 'attendance' }) {
  const {
    staffList = [],
    currentUser,
    canViewPayroll,
    canManageAttendance,
    showToast,
    navigate,
    syncStaffWithCloud
  } = usePos();

  const isAllowed = Boolean(canViewPayroll && canManageAttendance);
  const todayStr = getVietnamTodayString();
  const [initYear, initMonth] = todayStr.split('-').map(Number);

  const [activeSubTab, setActiveSubTab] = useState(initialTab);
  const [viewYear, setViewYear] = useState(initYear);
  const [viewMonth, setViewMonth] = useState(initMonth);
  const [selectedDate, setSelectedDate] = useState(todayStr);

  const [logs, setLogs] = useState([]);
  const [compensations, setCompensations] = useState({});
  const [payrollPeriod, setPayrollPeriod] = useState(null);
  const [payrollItemsByUser, setPayrollItemsByUser] = useState({});
  const [isLoading, setIsLoading] = useState(false);
  const [isSavingItem, setIsSavingItem] = useState(false);
  const [loadError, setLoadError] = useState('');
  const [editingLog, setEditingLog] = useState(null);
  const [editingCompStaff, setEditingCompStaff] = useState(null);

  const { startDate, endDate } = useMemo(
    () => getMonthBounds(viewYear, viewMonth),
    [viewYear, viewMonth]
  );
  const monthPrefix = `${viewYear}-${String(viewMonth).padStart(2, '0')}-`;

  // Chỉ tính chấm công & bảng lương cho Staff & Barista; Admin/Manager không chấm công
  const managedStaff = useMemo(() => {
    const seen = new Set();
    return (staffList || []).filter((s) => {
      if (!s || s.status === 'archived' || s.status === 'removed') return false;
      if (!ATTENDANCE_ELIGIBLE_ROLES.includes(s.role)) return false;
      if (seen.has(s.id)) return false;
      seen.add(s.id);
      return true;
    });
  }, [staffList]);

  const staffById = useMemo(() => {
    const map = {};
    managedStaff.forEach((s) => {
      map[s.id] = s;
    });
    return map;
  }, [managedStaff]);

  const loadData = useCallback(async () => {
    if (!isAllowed) return;
    setIsLoading(true);
    setLoadError('');
    try {
      const [fetchedLogs, fetchedComp, fetchedPayroll] = await Promise.all([
        fetchAllAttendanceLogs({ startDate, endDate }),
        fetchStaffCompensations(),
        fetchPayrollByRange({ startDate, endDate })
      ]);
      setLogs(fetchedLogs || []);
      setCompensations(fetchedComp || {});
      setPayrollPeriod(fetchedPayroll?.period || null);
      setPayrollItemsByUser(fetchedPayroll?.items || {});
    } catch (err) {
      setLoadError(err?.message || 'Không thể tải dữ liệu chấm công & bảng lương.');
    } finally {
      setIsLoading(false);
    }
  }, [isAllowed, startDate, endDate]);

  useEffect(() => {
    if (!isAllowed) return;
    if (typeof syncStaffWithCloud === 'function') syncStaffWithCloud();
    loadData();
  }, [isAllowed, loadData, syncStaffWithCloud]);

  // Chỉ giữ log của nhóm Staff & Barista trong tháng đang xem
  const eligibleLogs = useMemo(() => {
    return (logs || []).filter((l) => Boolean(staffById[l.userId]) && l.workDate?.startsWith(monthPrefix));
  }, [logs, staffById, monthPrefix]);

  const logsByDate = useMemo(() => {
    const map = new Map();
    for (const log of eligibleLogs) {
      const list = map.get(log.workDate) || [];
      list.push(log);
      map.set(log.workDate, list);
    }
    return map;
  }, [eligibleLogs]);

  const calendarCells = useMemo(
    () => buildMonthCalendarGrid(viewYear, viewMonth),
    [viewYear, viewMonth]
  );

  // Tự chọn ngày hợp lý khi đổi tháng
  useEffect(() => {
    if (selectedDate && selectedDate.startsWith(monthPrefix)) return;
    if (todayStr.startsWith(monthPrefix)) {
      setSelectedDate(todayStr);
      return;
    }
    const dates = Array.from(logsByDate.keys()).sort();
    setSelectedDate(dates.length > 0 ? dates[dates.length - 1] : startDate);
  }, [monthPrefix, selectedDate, todayStr, logsByDate, startDate]);

  // Tính bảng lương cho từng nhân viên (Staff & Barista)
  const payrollRows = useMemo(() => {
    return managedStaff.map((staff) => {
      const userLogs = eligibleLogs.filter((l) => l.userId === staff.id);
      const savedItem = payrollItemsByUser[staff.id] || null;
      const comp = compensations[staff.id] || {
        payType: savedItem?.payType || 'hourly',
        baseRate: savedItem?.rateSnapshot || 0,
        standardMonthlyDays: 26
      };

      const computed = computeEmployeePayroll({
        logs: userLogs,
        compensation: comp,
        adjustment: savedItem
          ? {
              bonusAmount: savedItem.bonusAmount,
              deductionAmount: savedItem.deductionAmount,
              advanceAmount: savedItem.advanceAmount
            }
          : {}
      });

      return {
        staff,
        ...computed,
        paymentStatus: savedItem?.paymentStatus || 'unpaid',
        paidAt: savedItem?.paidAt || null,
        note: savedItem?.note || ''
      };
    });
  }, [managedStaff, eligibleLogs, compensations, payrollItemsByUser]);

  const payrollTotals = useMemo(() => summarizePayrollTotals(payrollRows), [payrollRows]);
  const firstMissingLog = useMemo(
    () => eligibleLogs.find((l) => l.status === ATTENDANCE_STATUS.MISSING_CHECKOUT) || null,
    [eligibleLogs]
  );

  if (!isAllowed) {
    return (
      <AccessDeniedView
        requiredRole="Cửa hàng trưởng hoặc Quản lý (Manager/Admin)"
        onBack={() => {
          if (onBack) onBack();
          else navigate('/settings');
        }}
      />
    );
  }

  const periodTitle = `Kỳ lương Tháng ${String(viewMonth).padStart(2, '0')}/${viewYear}`;
  const isPeriodClosed = payrollPeriod?.status === 'closed';
  const selectedDayLogs = selectedDate ? (logsByDate.get(selectedDate) || []) : [];

  const handlePrevMonth = () => {
    triggerHaptic('light');
    if (viewMonth === 1) {
      setViewYear((y) => y - 1);
      setViewMonth(12);
    } else {
      setViewMonth((m) => m - 1);
    }
  };

  const handleNextMonth = () => {
    triggerHaptic('light');
    if (viewMonth === 12) {
      setViewYear((y) => y + 1);
      setViewMonth(1);
    } else {
      setViewMonth((m) => m + 1);
    }
  };

  const handleAdjustSave = async ({ logId, clockInAt, clockOutAt, reason }) => {
    await adminAdjustAttendanceLog({
      logId,
      clockInAt,
      clockOutAt,
      reason,
      adminId: currentUser?.id || null
    });
    showToast?.('Đã duyệt và cập nhật giờ chấm công!', 'success');
    await loadData();
  };

  const handleSaveCompensation = async ({ userId, payType, baseRate, standardMonthlyDays }) => {
    const saved = await upsertStaffCompensation({
      userId,
      payType,
      baseRate,
      standardMonthlyDays,
      updatedBy: currentUser?.id || null
    });
    if (saved?.userId) {
      setCompensations((prev) => ({ ...prev, [saved.userId]: saved }));
    }
    showToast?.('Đã lưu định mức lương!', 'success');
  };

  const handleSavePayrollItem = async (itemPayload) => {
    setIsSavingItem(true);
    try {
      const res = await savePayrollItemRecord({
        periodTitle,
        startDate,
        endDate,
        existingPeriodId: payrollPeriod?.id || null,
        item: itemPayload,
        actorId: currentUser?.id || null
      });
      if (res?.period) setPayrollPeriod(res.period);
      if (res?.item?.userId) {
        setPayrollItemsByUser((prev) => ({ ...prev, [res.item.userId]: res.item }));
      }
      showToast?.(
        itemPayload.paymentStatus === 'paid'
          ? 'Đã đánh dấu Đã trả lương!'
          : 'Đã lưu điều chỉnh lương!',
        'success'
      );
    } catch (err) {
      showToast?.(err?.message || 'Không thể lưu phiếu lương.', 'error');
    } finally {
      setIsSavingItem(false);
    }
  };

  const handleClosePeriod = async () => {
    if (!payrollPeriod?.id) {
      showToast?.('Hãy lưu hoặc đánh dấu trả ít nhất 1 nhân viên trước khi chốt kỳ.', 'info');
      return;
    }
    setIsSavingItem(true);
    try {
      const closed = await closePayrollPeriod({
        periodId: payrollPeriod.id,
        actorId: currentUser?.id || null
      });
      if (closed) setPayrollPeriod(closed);
      showToast?.('Đã chốt kỳ lương thành công!', 'success');
    } catch (err) {
      showToast?.(err?.message || 'Không thể chốt kỳ lương.', 'error');
    } finally {
      setIsSavingItem(false);
    }
  };

  return (
    <div data-testid="attendance-payroll-view" className="space-y-3.5 animate-slideInRight">
      {/* Header tối giản */}
      <div className="flex items-center justify-between gap-2 pb-1">
        <div className="flex items-center gap-2.5 min-w-0">
          <button
            type="button"
            data-testid="attendance-back-btn"
            onClick={() => {
              if (onBack) onBack();
              else navigate('/settings');
            }}
            className="touch-target w-9 h-9 rounded-xl bg-white border border-gray-200 hover:bg-forest-50 text-forest-900 transition-colors shadow-2xs flex items-center justify-center cursor-pointer"
            aria-label="Quay lại"
          >
            <ArrowLeft className="w-4 h-4" />
          </button>
          <h2 className="text-base font-black text-forest-900 tracking-tight truncate">
            Chấm công & Bảng lương
          </h2>
        </div>

        <button
          type="button"
          onClick={loadData}
          disabled={isLoading}
          aria-label="Làm mới"
          className="touch-target w-9 h-9 rounded-xl bg-white border border-gray-200 hover:bg-gray-50 text-gray-700 flex items-center justify-center cursor-pointer"
        >
          <RefreshCw className={`w-4 h-4 ${isLoading ? 'animate-spin' : ''}`} />
        </button>
      </div>

      {/* Thanh chuyển tháng kiểu Pocket Cal dùng chung cho cả 2 tab */}
      <div className="flex items-center justify-between gap-2 px-1">
        <div className="flex items-center gap-1.5">
          <button
            type="button"
            data-testid="admin-calendar-prev-month"
            onClick={handlePrevMonth}
            aria-label="Tháng trước"
            className="w-8 h-8 rounded-xl bg-white border border-gray-200 hover:bg-gray-100 text-gray-700 flex items-center justify-center cursor-pointer"
          >
            <ChevronLeft className="w-4 h-4" />
          </button>
          <span
            data-testid="admin-calendar-month-label"
            className="text-base font-black text-gray-900 px-1.5 tabular-nums"
          >
            Tháng {viewMonth}/{viewYear}
          </span>
          <button
            type="button"
            data-testid="admin-calendar-next-month"
            onClick={handleNextMonth}
            aria-label="Tháng sau"
            className="w-8 h-8 rounded-xl bg-white border border-gray-200 hover:bg-gray-100 text-gray-700 flex items-center justify-center cursor-pointer"
          >
            <ChevronRight className="w-4 h-4" />
          </button>
        </div>

        <span className="px-2.5 py-1 rounded-full bg-[#EAF5ED] text-[#214E34] text-[11px] font-black tabular-nums">
          {eligibleLogs.length} ca • {formatDurationMinutes(payrollTotals.totalValidMinutes)}
        </span>
      </div>

      {loadError && (
        <div role="alert" className="p-3 rounded-2xl bg-rose-50 border border-rose-200 text-rose-800 text-xs font-semibold">
          {loadError}
        </div>
      )}

      {/* Segmented Tabs tối giản */}
      <div role="tablist" className="grid grid-cols-2 gap-1 p-1 rounded-2xl bg-white border border-gray-200/80">
        <button
          type="button"
          role="tab"
          aria-selected={activeSubTab === 'attendance'}
          data-testid="tab-attendance-logs"
          onClick={() => setActiveSubTab('attendance')}
          className={`min-h-[40px] rounded-xl text-xs font-black transition-all cursor-pointer flex items-center justify-center gap-1.5 ${
            activeSubTab === 'attendance'
              ? 'bg-[#214E34] text-white shadow-xs'
              : 'text-gray-600 hover:bg-gray-50'
          }`}
        >
          <Clock className="w-3.5 h-3.5" aria-hidden="true" />
          <span>Chấm công</span>
        </button>

        <button
          type="button"
          role="tab"
          aria-selected={activeSubTab === 'payroll'}
          data-testid="tab-payroll-payable"
          onClick={() => setActiveSubTab('payroll')}
          className={`min-h-[40px] rounded-xl text-xs font-black transition-all cursor-pointer flex items-center justify-center gap-1.5 ${
            activeSubTab === 'payroll'
              ? 'bg-[#214E34] text-white shadow-xs'
              : 'text-gray-600 hover:bg-gray-50'
          }`}
        >
          <Banknote className="w-3.5 h-3.5" aria-hidden="true" />
          <span>Bảng lương</span>
        </button>
      </div>

      {/* TAB 1: LỊCH CHẤM CÔNG THÁNG KIỂU POCKET CAL */}
      {activeSubTab === 'attendance' && (
        <div className="space-y-3">
          {/* Lưới lịch tháng 7 cột */}
          <div
            data-testid="admin-attendance-calendar-grid"
            className="p-3 rounded-2xl bg-white border border-gray-100 shadow-2xs space-y-1.5"
          >
            <div className="grid grid-cols-7 gap-1 text-center">
              {WEEKDAY_HEADERS.map((wd) => (
                <span key={wd} className="text-[10px] font-bold text-gray-400 uppercase py-0.5">
                  {wd}
                </span>
              ))}
            </div>

            <div className={`grid grid-cols-7 gap-1.5 transition-opacity ${isLoading ? 'opacity-60' : 'opacity-100'}`}>
              {calendarCells.map((cell) => {
                if (!cell.isCurrentMonth) {
                  return <div key={cell.key} className="aspect-square" />;
                }

                const dayLogs = logsByDate.get(cell.dateStr) || [];
                const hasWork = dayLogs.length > 0;
                const isToday = cell.dateStr === todayStr;
                const isSelected = cell.dateStr === selectedDate;
                const hasMissing = dayLogs.some((l) => l.status === ATTENDANCE_STATUS.MISSING_CHECKOUT);
                const hasOpen = dayLogs.some((l) => l.status === ATTENDANCE_STATUS.OPEN);

                let cellStyle = 'bg-gray-50/70 border-gray-100 text-gray-400 hover:bg-gray-100/80';
                if (hasWork) {
                  if (hasMissing) {
                    cellStyle = 'bg-amber-50 border-amber-400 text-amber-950 shadow-2xs';
                  } else if (hasOpen) {
                    cellStyle = 'bg-emerald-50 border-emerald-500 text-emerald-950 shadow-2xs';
                  } else {
                    cellStyle = 'bg-[#EAF5ED] border-[#214E34] text-[#1E3D29] shadow-2xs';
                  }
                } else if (isToday) {
                  cellStyle = 'bg-white border-gray-300 text-gray-900';
                }

                return (
                  <button
                    key={cell.key}
                    type="button"
                    data-testid={`admin-calendar-day-${cell.dateStr}`}
                    onClick={() => {
                      triggerHaptic('light');
                      setSelectedDate(cell.dateStr);
                    }}
                    className={`relative aspect-square rounded-xl border-[1.5px] p-1 flex flex-col items-start justify-between transition-all cursor-pointer focus-visible:ring-2 focus-visible:ring-[#214E34] ${cellStyle} ${
                      isSelected ? 'ring-2 ring-[#214E34] ring-offset-1 scale-[1.02]' : ''
                    }`}
                  >
                    <div className="w-full flex items-center justify-between">
                      <span className={`text-[11px] leading-none tabular-nums ${hasWork || isToday ? 'font-black' : 'font-semibold'}`}>
                        {cell.day}
                      </span>
                      {isToday && (
                        <span
                          aria-hidden="true"
                          className={`w-1.5 h-1.5 rounded-full ${hasOpen ? 'bg-emerald-500 animate-pulse' : 'bg-rose-500'}`}
                        />
                      )}
                    </div>

                    {hasWork && (
                      <span className="w-full text-[9px] font-extrabold leading-none truncate text-left tabular-nums opacity-90">
                        {hasMissing ? 'Thiếu' : `${dayLogs.length} ca`}
                      </span>
                    )}
                  </button>
                );
              })}
            </div>
          </div>

          {/* Chi tiết các ca làm trong ngày đang chọn */}
          <div
            data-testid="admin-selected-day-details"
            className="rounded-2xl bg-white border border-gray-100 shadow-2xs p-3 space-y-2.5"
          >
            <div className="flex items-center justify-between">
              <span className="text-xs font-black text-gray-900">
                {selectedDate ? formatShortDate(selectedDate) : ''}
              </span>
              <span className="text-[11px] font-semibold text-gray-400">
                {selectedDayLogs.length > 0 ? `${selectedDayLogs.length} ca làm` : 'Không có ca làm'}
              </span>
            </div>

            {selectedDayLogs.length > 0 && (
              <div className="space-y-2">
                {selectedDayLogs.map((log) => {
                  const staff = staffById[log.userId];
                  const staffName = staff?.name || 'Nhân viên';
                  const isMissing = log.status === ATTENDANCE_STATUS.MISSING_CHECKOUT;
                  const isOpen = log.status === ATTENDANCE_STATUS.OPEN;

                  return (
                    <div
                      key={log.id}
                      className={`p-2.5 rounded-xl border space-y-1.5 ${
                        isMissing ? 'bg-amber-50/70 border-amber-200' : 'bg-[#F8FAF9] border-gray-100'
                      }`}
                    >
                      <div className="flex items-center justify-between gap-2">
                        <div className="min-w-0 flex items-center gap-1.5">
                          <span className="text-xs font-black text-gray-900 truncate">{staffName}</span>
                          <span className="text-[10.5px] font-semibold text-gray-500">
                            • {getShortShiftName(log.shiftName)}
                          </span>
                        </div>
                        <span
                          className={`px-2 py-0.5 rounded-full text-[10px] font-extrabold border shrink-0 ${
                            isMissing
                              ? 'bg-amber-100 text-amber-900 border-amber-300'
                              : isOpen
                              ? 'bg-emerald-50 text-emerald-700 border-emerald-200'
                              : log.status === ATTENDANCE_STATUS.ADJUSTED
                              ? 'bg-blue-50 text-blue-700 border-blue-200'
                              : 'bg-[#EAF5ED] text-[#214E34] border-[#BBE3C8]'
                          }`}
                        >
                          {isMissing
                            ? 'Chưa tan ca'
                            : isOpen
                            ? 'Đang làm'
                            : log.status === ATTENDANCE_STATUS.ADJUSTED
                            ? 'Đã duyệt'
                            : 'Hoàn tất'}
                        </span>
                      </div>

                      <div className="flex items-center justify-between gap-2">
                        <div className="text-xs flex items-center gap-2">
                          <span className="font-mono font-bold text-gray-800 tabular-nums">
                            {formatTimeHM(log.clockInAt)} {'→'} {log.clockOutAt ? formatTimeHM(log.clockOutAt) : '--:--'}
                          </span>
                          <span className="font-black text-[#214E34] tabular-nums">
                            {isOpen ? 'Đang làm' : isMissing ? 'Chờ duyệt' : formatDurationMinutes(log.workedMinutes)}
                          </span>
                        </div>

                        <button
                          type="button"
                          data-testid={`adjust-log-btn-${log.id}`}
                          onClick={() => setEditingLog({ ...log, staffName })}
                          className={`px-2.5 py-1 rounded-lg text-[11px] font-black flex items-center gap-1 cursor-pointer transition-colors ${
                            isMissing
                              ? 'bg-amber-600 hover:bg-amber-700 text-white'
                              : 'bg-white border border-gray-200 hover:bg-gray-100 text-gray-700'
                          }`}
                        >
                          <Edit3 className="w-3 h-3" aria-hidden="true" />
                          <span>{isMissing ? 'Bổ sung' : 'Sửa'}</span>
                        </button>
                      </div>

                      {log.adjustedReason && (
                        <p className="text-[10.5px] text-blue-700 font-medium">
                          Duyệt: {log.adjustedReason}
                        </p>
                      )}
                    </div>
                  );
                })}
              </div>
            )}
          </div>
        </div>
      )}

      {/* TAB 2: BẢNG LƯƠNG TỐI GIẢN */}
      {activeSubTab === 'payroll' && (
        <div className="space-y-3">
          {/* Thanh tổng gọn 1 dòng */}
          <div className="p-3.5 rounded-2xl bg-white border border-gray-100 shadow-2xs flex items-center justify-between gap-2">
            <div>
              <p className="text-[11px] font-bold text-gray-500">Tổng lương tháng {viewMonth}/{viewYear}</p>
              <p data-testid="kpi-total-payroll" className="text-lg font-black text-[#214E34] tabular-nums leading-tight mt-0.5">
                {formatVND(payrollTotals.totalNetSalary)}
              </p>
              <p className="text-[11px] font-semibold text-gray-500 mt-0.5 tabular-nums">
                Còn trả <span className="text-amber-700 font-bold">{formatVND(payrollTotals.totalUnpaidSalary)}</span>
                {' • '}Đã trả <span className="text-emerald-700 font-bold">{formatVND(payrollTotals.totalPaidSalary)}</span>
              </p>
            </div>

            {isPeriodClosed ? (
              <span className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-xl bg-emerald-50 text-emerald-800 border border-emerald-200 text-xs font-black shrink-0">
                <Lock className="w-3.5 h-3.5" aria-hidden="true" />
                <span>Đã chốt</span>
              </span>
            ) : (
              <button
                type="button"
                data-testid="close-payroll-period-btn"
                disabled={isSavingItem || !payrollPeriod?.id}
                onClick={handleClosePeriod}
                className="min-h-[38px] px-3 py-1.5 rounded-xl bg-[#214E34] hover:bg-[#193d28] text-white text-xs font-black flex items-center gap-1.5 cursor-pointer disabled:opacity-45 shrink-0"
              >
                <CheckCircle2 className="w-3.5 h-3.5" aria-hidden="true" />
                <span>Chốt kỳ</span>
              </button>
            )}
          </div>

          {firstMissingLog && (
            <div role="alert" className="px-3 py-2 rounded-xl bg-amber-50 border border-amber-200 text-amber-900 text-xs flex items-center justify-between gap-2">
              <span className="font-semibold flex items-center gap-1.5">
                <AlertTriangle className="w-3.5 h-3.5 text-amber-600 shrink-0" />
                <span>Có ca chưa tan ca cần duyệt</span>
              </span>
              <button
                type="button"
                onClick={() => {
                  setSelectedDate(firstMissingLog.workDate);
                  setActiveSubTab('attendance');
                }}
                className="px-2.5 py-1 rounded-lg bg-amber-600 text-white font-bold text-[11px] shrink-0 cursor-pointer"
              >
                Xem ngày
              </button>
            </div>
          )}

          {/* Danh sách thẻ lương từng nhân viên */}
          <div className="space-y-2">
            {payrollRows.length === 0 ? (
              <div className="p-6 rounded-2xl bg-white border border-gray-100 text-center space-y-1">
                <Users className="w-6 h-6 text-gray-300 mx-auto" />
                <p className="text-xs font-bold text-gray-600">Chưa có nhân viên Thu ngân / Pha chế</p>
              </div>
            ) : (
              payrollRows.map((row) => (
                <PayrollSummaryCard
                  key={row.staff.id}
                  row={row}
                  isPeriodClosed={isPeriodClosed}
                  isSaving={isSavingItem}
                  onSaveItem={handleSavePayrollItem}
                  onEditCompensation={(staffId) => {
                    const target = staffById[staffId] || row.staff;
                    setEditingCompStaff(target);
                  }}
                />
              ))
            )}
          </div>
        </div>
      )}

      <AdjustAttendanceModal
        isOpen={Boolean(editingLog)}
        log={editingLog}
        staffName={editingLog?.staffName}
        onClose={() => setEditingLog(null)}
        onSave={handleAdjustSave}
      />

      <EditCompensationModal
        isOpen={Boolean(editingCompStaff)}
        staff={editingCompStaff}
        compensation={editingCompStaff ? compensations[editingCompStaff.id] : null}
        onClose={() => setEditingCompStaff(null)}
        onSave={handleSaveCompensation}
      />
    </div>
  );
}
