import React, { useState, useEffect, useMemo } from 'react';
import {
  ChevronLeft,
  ChevronRight,
  LogIn,
  LogOut,
  X,
  AlertTriangle,
  Clock
} from 'lucide-react';
import { usePos } from '../../store/PosContext';
import { triggerHaptic } from '../../utils/haptics';
import {
  ATTENDANCE_STATUS,
  calculateWorkedMinutes,
  formatDurationMinutes
} from '../../utils/payrollEngine';
import {
  VIETNAM_TIMEZONE,
  formatShortDate,
  getVietnamTodayString
} from '../../utils/dateTime';

const WEEKDAY_HEADERS = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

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

function formatCompactDuration(minutes) {
  const safe = Math.max(0, Math.floor(Number(minutes) || 0));
  const h = Math.floor(safe / 60);
  const m = safe % 60;
  if (h === 0) return `${m}p`;
  if (m === 0) return `${h}g`;
  return `${h}g${String(m).padStart(2, '0')}`;
}

function getShortShiftName(shiftName) {
  if (!shiftName) return 'Ca làm';
  return String(shiftName).split('(')[0].trim() || shiftName;
}

function getStatusBadge(status) {
  if (status === ATTENDANCE_STATUS.OPEN) {
    return { label: 'Đang làm', className: 'bg-emerald-50 text-emerald-700 border-emerald-200' };
  }
  if (status === ATTENDANCE_STATUS.MISSING_CHECKOUT) {
    return { label: 'Chưa tan ca', className: 'bg-amber-50 text-amber-800 border-amber-200' };
  }
  if (status === ATTENDANCE_STATUS.ADJUSTED) {
    return { label: 'Đã duyệt', className: 'bg-blue-50 text-blue-700 border-blue-200' };
  }
  return { label: 'Hoàn tất', className: 'bg-[#EAF5ED] text-[#214E34] border-[#BBE3C8]' };
}

/**
 * Tạo lưới lịch tháng 7 cột (Thứ 2 -> Chủ Nhật) kiểu Pocket Cal
 */
export function buildMonthCalendarGrid(year, month) {
  const firstOfMonth = new Date(year, month - 1, 1);
  const daysInMonth = new Date(year, month, 0).getDate();
  // getDay(): CN=0, T2=1..T7=6 -> chuyển về T2=0..CN=6
  const startOffset = (firstOfMonth.getDay() + 6) % 7;

  const cells = [];
  for (let i = 0; i < startOffset; i++) {
    cells.push({ key: `empty-start-${i}`, isCurrentMonth: false });
  }
  for (let day = 1; day <= daysInMonth; day++) {
    const dateStr = `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
    cells.push({ key: dateStr, day, dateStr, isCurrentMonth: true });
  }
  while (cells.length % 7 !== 0) {
    cells.push({ key: `empty-end-${cells.length}`, isCurrentMonth: false });
  }
  return cells;
}

/**
 * Modal "Chấm công của tôi" tối giản kiểu lịch tháng Pocket Cal (Staff / Barista).
 * Quy tắc bảo mật: KHÔNG hiển thị đơn giá hoặc tiền lương.
 */
export default function MyAttendanceModal({ isOpen, onClose }) {
  const {
    myAttendanceLogs = [],
    activeShiftLog,
    staleOpenShiftLog,
    isLoadingAttendance,
    isAttendanceBusy,
    clockInShift,
    clockOutShift,
    loadAttendanceMonth
  } = usePos();

  const todayStr = getVietnamTodayString();
  const [initYear, initMonth] = todayStr.split('-').map(Number);

  const [viewYear, setViewYear] = useState(initYear);
  const [viewMonth, setViewMonth] = useState(initMonth);
  const [selectedDate, setSelectedDate] = useState(todayStr);
  const [confirmingClockOut, setConfirmingClockOut] = useState(false);

  // Đóng bằng phím Escape
  useEffect(() => {
    if (!isOpen) return;
    const handleKeyDown = (e) => {
      if (e.key === 'Escape') onClose?.();
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [isOpen, onClose]);

  // Reset khi đóng/mở modal và tải dữ liệu tháng đang xem
  useEffect(() => {
    if (!isOpen) {
      setConfirmingClockOut(false);
      return;
    }
    loadAttendanceMonth?.(viewYear, viewMonth);
  }, [isOpen, viewYear, viewMonth, loadAttendanceMonth]);

  const monthPrefix = `${viewYear}-${String(viewMonth).padStart(2, '0')}-`;

  // Nhóm bản ghi trong tháng theo ngày YYYY-MM-DD
  const logsByDate = useMemo(() => {
    const map = new Map();
    for (const log of myAttendanceLogs || []) {
      if (!log?.workDate || !log.workDate.startsWith(monthPrefix)) continue;
      const list = map.get(log.workDate) || [];
      list.push(log);
      map.set(log.workDate, list);
    }
    return map;
  }, [myAttendanceLogs, monthPrefix]);

  // Tổng công trong tháng đang xem
  const monthSummary = useMemo(() => {
    let shiftCount = 0;
    let totalMinutes = 0;
    for (const dayLogs of logsByDate.values()) {
      for (const log of dayLogs) {
        if (log.status === ATTENDANCE_STATUS.COMPLETED || log.status === ATTENDANCE_STATUS.ADJUSTED) {
          shiftCount += 1;
          totalMinutes += Number(log.workedMinutes) || 0;
        }
      }
    }
    return { shiftCount, totalMinutes };
  }, [logsByDate]);

  const calendarCells = useMemo(
    () => buildMonthCalendarGrid(viewYear, viewMonth),
    [viewYear, viewMonth]
  );

  // Khi chuyển tháng, tự chọn ngày đi làm gần nhất trong tháng đó (hoặc hôm nay nếu cùng tháng)
  useEffect(() => {
    if (!isOpen) return;
    if (selectedDate && selectedDate.startsWith(monthPrefix)) return;
    if (todayStr.startsWith(monthPrefix)) {
      setSelectedDate(todayStr);
      return;
    }
    const datesWithWork = Array.from(logsByDate.keys()).sort();
    setSelectedDate(datesWithWork.length > 0 ? datesWithWork[datesWithWork.length - 1] : null);
  }, [isOpen, monthPrefix, selectedDate, todayStr, logsByDate]);

  if (!isOpen) return null;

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

  const handleClockIn = async () => {
    triggerHaptic('medium');
    const res = await clockInShift?.();
    if (res?.ok) {
      setViewYear(initYear);
      setViewMonth(initMonth);
      setSelectedDate(todayStr);
    }
  };

  const handleClockOut = async () => {
    triggerHaptic('medium');
    const res = await clockOutShift?.();
    if (res?.ok) {
      setConfirmingClockOut(false);
    }
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="my-attendance-title"
      data-testid="my-attendance-modal"
      className="fixed inset-0 z-50 bg-black/45 backdrop-blur-xs flex items-end sm:items-center justify-center p-0 sm:p-4 animate-fadeIn"
      onClick={onClose}
    >
      <div
        onClick={(e) => e.stopPropagation()}
        className="w-full max-w-md max-h-[92dvh] bg-white rounded-t-[28px] sm:rounded-[28px] shadow-2xl border border-gray-100 flex flex-col overflow-hidden"
      >
        {/* Header tối giản */}
        <div className="px-5 pt-4 pb-2.5 flex items-center justify-between gap-2 shrink-0">
          <h2
            id="my-attendance-title"
            className="text-base font-black text-gray-900 tracking-tight"
          >
            Chấm công của tôi
          </h2>
          <button
            type="button"
            onClick={onClose}
            aria-label="Đóng"
            data-testid="close-my-attendance-btn"
            className="touch-target w-9 h-9 rounded-xl bg-gray-100 hover:bg-gray-200 text-gray-700 flex items-center justify-center cursor-pointer focus-visible:ring-2 focus-visible:ring-[#214E34]"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Nội dung chính */}
        <div className="flex-1 overflow-y-auto px-4 pb-4 space-y-3.5">
          {/* Cảnh báo ca quên tan ca hôm trước (1 dòng gọn) */}
          {staleOpenShiftLog && (
            <div
              role="alert"
              data-testid="stale-shift-warning"
              className="px-3 py-2 rounded-xl bg-amber-50 border border-amber-200 flex items-center gap-2 text-amber-900 text-[11.5px] font-semibold"
            >
              <AlertTriangle className="w-4 h-4 text-amber-600 shrink-0" />
              <span>Ca {formatShortDate(staleOpenShiftLog.workDate)} chưa tan ca.</span>
            </div>
          )}

          {/* Thanh điều hướng tháng kiểu Pocket Cal */}
          <div className="flex items-center justify-between gap-2 pt-0.5">
            <div className="flex items-center gap-1.5">
              <button
                type="button"
                onClick={handlePrevMonth}
                aria-label="Tháng trước"
                data-testid="calendar-prev-month"
                className="w-8 h-8 rounded-xl bg-gray-100 hover:bg-gray-200 text-gray-700 flex items-center justify-center cursor-pointer focus-visible:ring-2 focus-visible:ring-[#214E34]"
              >
                <ChevronLeft className="w-4 h-4" />
              </button>
              <span
                data-testid="calendar-month-label"
                className="text-base font-black text-gray-900 px-1 tabular-nums"
              >
                Tháng {viewMonth}/{viewYear}
              </span>
              <button
                type="button"
                onClick={handleNextMonth}
                aria-label="Tháng sau"
                data-testid="calendar-next-month"
                className="w-8 h-8 rounded-xl bg-gray-100 hover:bg-gray-200 text-gray-700 flex items-center justify-center cursor-pointer focus-visible:ring-2 focus-visible:ring-[#214E34]"
              >
                <ChevronRight className="w-4 h-4" />
              </button>
            </div>

            <span
              data-testid="calendar-month-summary"
              className="px-2.5 py-1 rounded-full bg-[#EAF5ED] text-[#214E34] text-[11px] font-black tabular-nums"
            >
              {monthSummary.shiftCount} ca • {formatDurationMinutes(monthSummary.totalMinutes)}
            </span>
          </div>

          {/* Lưới lịch 7 cột kiểu Pocket Cal */}
          <div data-testid="my-attendance-calendar-grid" className="space-y-1.5">
            <div className="grid grid-cols-7 gap-1 text-center">
              {WEEKDAY_HEADERS.map((wd) => (
                <span key={wd} className="text-[10px] font-bold text-gray-400 uppercase py-0.5">
                  {wd}
                </span>
              ))}
            </div>

            <div className={`grid grid-cols-7 gap-1.5 transition-opacity ${isLoadingAttendance ? 'opacity-60' : 'opacity-100'}`}>
              {calendarCells.map((cell) => {
                if (!cell.isCurrentMonth) {
                  return <div key={cell.key} className="aspect-square" />;
                }

                const dayLogs = logsByDate.get(cell.dateStr) || [];
                const hasWork = dayLogs.length > 0;
                const isToday = cell.dateStr === todayStr;
                const isSelected = cell.dateStr === selectedDate;
                const hasOpen = dayLogs.some((l) => l.status === ATTENDANCE_STATUS.OPEN);
                const hasMissing = dayLogs.some((l) => l.status === ATTENDANCE_STATUS.MISSING_CHECKOUT);

                const totalDayMinutes = dayLogs.reduce((acc, l) => {
                  if (l.status === ATTENDANCE_STATUS.COMPLETED || l.status === ATTENDANCE_STATUS.ADJUSTED) {
                    return acc + (Number(l.workedMinutes) || 0);
                  }
                  return acc;
                }, 0);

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

                const subText = hasOpen
                  ? formatTimeHM(dayLogs[0]?.clockInAt)
                  : hasMissing
                  ? 'Thiếu'
                  : totalDayMinutes > 0
                  ? formatCompactDuration(totalDayMinutes)
                  : hasWork
                  ? formatTimeHM(dayLogs[0]?.clockInAt)
                  : '';

                return (
                  <button
                    key={cell.key}
                    type="button"
                    data-testid={`calendar-day-${cell.dateStr}`}
                    data-worked={hasWork ? 'true' : 'false'}
                    onClick={() => {
                      triggerHaptic('light');
                      setSelectedDate(cell.dateStr);
                    }}
                    aria-label={`Ngày ${cell.day} tháng ${viewMonth}${hasWork ? `, có ${dayLogs.length} ca làm` : ''}`}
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

                    {subText && (
                      <span className="w-full text-[9px] font-extrabold leading-none truncate text-left tabular-nums opacity-90">
                        {subText}
                      </span>
                    )}
                  </button>
                );
              })}
            </div>
          </div>

          {/* Thẻ chi tiết ca làm của ngày đang bấm (chỉ ý chính) */}
          {selectedDate && (
            <div
              data-testid="selected-day-detail-card"
              className="rounded-2xl bg-[#F8FAF9] border border-gray-200/80 p-3 space-y-2"
            >
              <div className="flex items-center justify-between">
                <span className="text-xs font-black text-gray-900">
                  {formatShortDate(selectedDate)}
                </span>
                {selectedDayLogs.length === 0 && (
                  <span className="text-[11px] font-semibold text-gray-400">Không có ca làm</span>
                )}
              </div>

              {selectedDayLogs.length > 0 && (
                <div className="space-y-2">
                  {selectedDayLogs.map((log) => {
                    const badge = getStatusBadge(log.status);
                    const liveMins =
                      log.status === ATTENDANCE_STATUS.OPEN
                        ? calculateWorkedMinutes(log.clockInAt, new Date().toISOString())
                        : log.workedMinutes;

                    return (
                      <div
                        key={log.id}
                        className="p-2.5 rounded-xl bg-white border border-gray-100 space-y-1.5"
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className="text-xs font-bold text-gray-800">
                            {getShortShiftName(log.shiftName)}
                          </span>
                          <span className={`px-2 py-0.5 rounded-full text-[10px] font-extrabold border ${badge.className}`}>
                            {badge.label}
                          </span>
                        </div>

                        <div className="flex items-center justify-between text-xs">
                          <span className="font-mono font-bold text-gray-900 tabular-nums flex items-center gap-1">
                            <Clock className="w-3.5 h-3.5 text-[#214E34]" aria-hidden="true" />
                            <span>
                              {formatTimeHM(log.clockInAt)} {'→'} {log.clockOutAt ? formatTimeHM(log.clockOutAt) : '--:--'}
                            </span>
                          </span>
                          <span className="font-black text-[#214E34] tabular-nums">
                            {log.status === ATTENDANCE_STATUS.MISSING_CHECKOUT
                              ? 'Chờ duyệt'
                              : formatDurationMinutes(liveMins)}
                          </span>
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
          )}
        </div>

        {/* Nút thao tác nhanh Vào ca / Tan ca ở đáy */}
        <div className="px-4 py-3 bg-gray-50/90 border-t border-gray-100 shrink-0">
          {activeShiftLog ? (
            confirmingClockOut ? (
              <div className="grid grid-cols-2 gap-2">
                <button
                  type="button"
                  onClick={() => setConfirmingClockOut(false)}
                  disabled={isAttendanceBusy}
                  className="min-h-[44px] rounded-xl bg-white border border-gray-200 text-gray-700 text-xs font-bold cursor-pointer"
                >
                  Hủy
                </button>
                <button
                  type="button"
                  data-testid="confirm-clock-out-btn"
                  onClick={handleClockOut}
                  disabled={isAttendanceBusy}
                  className="min-h-[44px] rounded-xl bg-rose-600 hover:bg-rose-700 text-white text-xs font-black flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-60"
                >
                  <LogOut className="w-4 h-4" />
                  <span>{isAttendanceBusy ? 'Đang lưu...' : 'Xác nhận Tan ca'}</span>
                </button>
              </div>
            ) : (
              <button
                type="button"
                data-testid="clock-out-btn"
                onClick={() => setConfirmingClockOut(true)}
                disabled={isAttendanceBusy}
                className="w-full min-h-[44px] rounded-xl bg-rose-600 hover:bg-rose-700 text-white text-xs font-black flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-60"
              >
                <LogOut className="w-4 h-4" />
                <span>Tan ca (vào lúc {formatTimeHM(activeShiftLog.clockInAt)})</span>
              </button>
            )
          ) : (
            <button
              type="button"
              data-testid="clock-in-btn"
              onClick={handleClockIn}
              disabled={isAttendanceBusy}
              className="w-full min-h-[44px] rounded-xl bg-[#214E34] hover:bg-[#193d28] text-white text-xs font-black flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-60"
            >
              <LogIn className="w-4 h-4" />
              <span>{isAttendanceBusy ? 'Đang lưu...' : 'Vào ca'}</span>
            </button>
          )}
        </div>
      </div>
    </div>
  );
}
