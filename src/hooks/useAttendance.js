import { useState, useEffect, useCallback, useMemo } from 'react';
import { supabase, isSupabaseConfigured } from '../lib/supabase.js';
import {
  fetchMyAttendanceLogs,
  clockInWithServerTime,
  clockOutWithServerTime,
  mapAttendanceFromDb
} from '../lib/attendanceApi.js';
import { ATTENDANCE_STATUS, detectStaleOpenShift } from '../utils/payrollEngine.js';
import { getVietnamTodayString } from '../utils/dateTime.js';

function getMonthBounds(year, month) {
  const startDate = `${year}-${String(month).padStart(2, '0')}-01`;
  const lastDay = new Date(year, month, 0).getDate();
  const endDate = `${year}-${String(month).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}`;
  return { startDate, endDate };
}

function mergeLogsById(existingLogs, incomingLogs) {
  const byId = new Map();
  for (const log of existingLogs || []) {
    if (log?.id) byId.set(log.id, log);
  }
  for (const log of incomingLogs || []) {
    if (log?.id) byId.set(log.id, log);
  }
  return Array.from(byId.values()).sort(
    (a, b) => new Date(b.clockInAt || 0) - new Date(a.clockInAt || 0)
  );
}

function getDismissKey(userId, dateStr) {
  return `goc_pos_clockin_prompt_dismissed_${userId}_${dateStr}`;
}

/**
 * Hook quản lý trạng thái Chấm công cá nhân của phiên đăng nhập hiện tại.
 * - Chỉ áp dụng cho nhóm nhân viên cần chấm công (staff, barista); Admin & Manager không chấm công.
 * - Không truy vấn hoặc lưu bất kỳ dữ liệu tiền lương nào (đảm bảo ẩn lương với nhân viên).
 */
export const ATTENDANCE_ELIGIBLE_ROLES = ['staff', 'barista'];

export function useAttendance({ currentUser, currentRole, isAuthenticated, showToast }) {
  const userId = currentUser?.id || null;
  const shiftName = currentUser?.shiftName || 'Ca Sáng (06:30 - 14:30)';
  const isAttendanceEligible = ATTENDANCE_ELIGIBLE_ROLES.includes(currentRole);

  const [myAttendanceLogs, setMyAttendanceLogs] = useState([]);
  const [isLoadingAttendance, setIsLoadingAttendance] = useState(false);
  const [isAttendanceBusy, setIsAttendanceBusy] = useState(false);
  const [hasDismissedClockInPrompt, setHasDismissedClockInPrompt] = useState(false);
  const [isMyAttendanceModalOpen, setIsMyAttendanceModalOpen] = useState(false);

  const todayStr = getVietnamTodayString();

  // Khôi phục trạng thái "Để sau" cho ngày hôm nay (tránh hiện lại banner liên tục)
  useEffect(() => {
    if (!userId) {
      setHasDismissedClockInPrompt(false);
      return;
    }
    try {
      const dismissed = sessionStorage.getItem(getDismissKey(userId, todayStr)) === '1';
      setHasDismissedClockInPrompt(dismissed);
    } catch {
      setHasDismissedClockInPrompt(false);
    }
  }, [userId, todayStr]);

  const loadAttendanceMonth = useCallback(async (year, month) => {
    if (!userId || !isAuthenticated || !isAttendanceEligible) {
      setMyAttendanceLogs([]);
      return [];
    }
    setIsLoadingAttendance(true);
    try {
      const { startDate, endDate } = getMonthBounds(year, month);
      const logs = await fetchMyAttendanceLogs({ userId, startDate, endDate });
      setMyAttendanceLogs((prev) => mergeLogsById(prev, logs));
      return logs;
    } catch (err) {
      console.warn('[Attendance] Không thể tải lịch sử chấm công tháng:', err?.message);
      return [];
    } finally {
      setIsLoadingAttendance(false);
    }
  }, [userId, isAuthenticated, isAttendanceEligible]);

  const refreshMyAttendance = useCallback(async () => {
    const today = getVietnamTodayString();
    const [y, m] = today.split('-').map(Number);
    return loadAttendanceMonth(y, m);
  }, [loadAttendanceMonth]);

  // Tự động tải tháng hiện tại khi nhân viên thuộc diện chấm công đăng nhập / khôi phục phiên
  useEffect(() => {
    if (isAuthenticated && userId && isAttendanceEligible) {
      refreshMyAttendance();
    } else {
      setMyAttendanceLogs([]);
      setIsMyAttendanceModalOpen(false);
    }
  }, [isAuthenticated, userId, isAttendanceEligible, refreshMyAttendance]);

  // Đăng ký Realtime cho chấm công cá nhân (đồng bộ đa thiết bị & khi Admin điều chỉnh giờ)
  useEffect(() => {
    if (!isSupabaseConfigured || !supabase || !isAuthenticated || !userId || !isAttendanceEligible) return;

    const channel = supabase
      .channel(`goc_attendance_${userId}`)
      .on(
        'postgres_changes',
        {
          event: '*',
          schema: 'public',
          table: 'attendance_logs',
          filter: `user_id=eq.${userId}`
        },
        (payload) => {
          if (payload.eventType === 'INSERT' || payload.eventType === 'UPDATE') {
            const mapped = mapAttendanceFromDb(payload.new);
            if (!mapped) return;
            setMyAttendanceLogs((prev) => {
              const idx = prev.findIndex((item) => item.id === mapped.id);
              if (idx >= 0) {
                const next = [...prev];
                next[idx] = mapped;
                return next;
              }
              return [mapped, ...prev];
            });
          } else if (payload.eventType === 'DELETE') {
            const delId = payload.old?.id;
            if (delId) {
              setMyAttendanceLogs((prev) => prev.filter((item) => item.id !== delId));
            }
          }
        }
      )
      .subscribe();

    return () => {
      try {
        supabase.removeChannel(channel);
      } catch {
        // ignore cleanup errors
      }
    };
  }, [isAuthenticated, userId]);

  // Ca đang mở trong ngày hôm nay (không tính ca quên tan ca từ ngày trước)
  const activeShiftLog = useMemo(() => {
    const today = getVietnamTodayString();
    return (
      myAttendanceLogs.find(
        (log) => log.status === ATTENDANCE_STATUS.OPEN && !detectStaleOpenShift(log, today)
      ) || null
    );
  }, [myAttendanceLogs]);

  // Ca mở bị treo từ ngày hôm trước
  const staleOpenShiftLog = useMemo(() => {
    const today = getVietnamTodayString();
    return (
      myAttendanceLogs.find(
        (log) => log.status === ATTENDANCE_STATUS.OPEN && detectStaleOpenShift(log, today)
      ) || null
    );
  }, [myAttendanceLogs]);

  const hasClockedInToday = useMemo(() => {
    const today = getVietnamTodayString();
    return myAttendanceLogs.some((log) => log.workDate === today);
  }, [myAttendanceLogs]);

  const dismissClockInPrompt = useCallback(() => {
    setHasDismissedClockInPrompt(true);
    if (!userId) return;
    try {
      sessionStorage.setItem(getDismissKey(userId, getVietnamTodayString()), '1');
    } catch {
      // ignore
    }
  }, [userId]);

  const clockInShift = useCallback(async (note = '') => {
    if (!userId) return { ok: false, error: 'Chưa xác định tài khoản nhân viên.' };
    setIsAttendanceBusy(true);
    try {
      const created = await clockInWithServerTime({ userId, shiftName, note });
      setMyAttendanceLogs((prev) => {
        const filtered = prev.filter((item) => item.id !== created.id);
        return [created, ...filtered];
      });
      setHasDismissedClockInPrompt(true);
      showToast?.('Đã chấm công Vào ca theo giờ hệ thống!', 'success');
      return { ok: true, data: created };
    } catch (err) {
      const message = err?.message || 'Không thể chấm công vào ca.';
      showToast?.(message, 'error');
      return { ok: false, error: message };
    } finally {
      setIsAttendanceBusy(false);
    }
  }, [userId, shiftName, showToast]);

  const clockOutShift = useCallback(async (note = '') => {
    if (!userId) return { ok: false, error: 'Chưa xác định tài khoản nhân viên.' };
    setIsAttendanceBusy(true);
    try {
      const updated = await clockOutWithServerTime({ userId, note });
      setMyAttendanceLogs((prev) => {
        const idx = prev.findIndex((item) => item.id === updated.id);
        if (idx >= 0) {
          const next = [...prev];
          next[idx] = updated;
          return next;
        }
        return [updated, ...prev];
      });
      showToast?.('Đã chấm công Tan ca thành công!', 'success');
      return { ok: true, data: updated };
    } catch (err) {
      const message = err?.message || 'Không thể chấm công tan ca.';
      showToast?.(message, 'error');
      return { ok: false, error: message };
    } finally {
      setIsAttendanceBusy(false);
    }
  }, [userId, showToast]);

  return useMemo(() => ({
    isAttendanceEligible,
    myAttendanceLogs,
    activeShiftLog,
    staleOpenShiftLog,
    hasClockedInToday,
    isLoadingAttendance,
    isAttendanceBusy,
    hasDismissedClockInPrompt,
    isMyAttendanceModalOpen,
    setIsMyAttendanceModalOpen,
    dismissClockInPrompt,
    refreshMyAttendance,
    loadAttendanceMonth,
    clockInShift,
    clockOutShift
  }), [
    isAttendanceEligible,
    myAttendanceLogs,
    activeShiftLog,
    staleOpenShiftLog,
    hasClockedInToday,
    isLoadingAttendance,
    isAttendanceBusy,
    hasDismissedClockInPrompt,
    isMyAttendanceModalOpen,
    dismissClockInPrompt,
    refreshMyAttendance,
    loadAttendanceMonth,
    clockInShift,
    clockOutShift
  ]);
}
