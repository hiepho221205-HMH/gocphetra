import React from 'react';
import { Clock, LogIn, X } from 'lucide-react';
import { usePos } from '../../store/PosContext';
import { triggerHaptic } from '../../utils/haptics';

/**
 * Banner gợi ý chấm công nhẹ nhàng khi nhân viên đăng nhập / mở app vào ngày mới
 * mà chưa có ca đang mở. Không chặn thao tác bán hàng hay pha chế.
 */
export default function AttendancePromptBanner() {
  const {
    isAttendanceEligible,
    activeShiftLog,
    hasClockedInToday,
    hasDismissedClockInPrompt,
    isLoadingAttendance,
    isAttendanceBusy,
    clockInShift,
    dismissClockInPrompt,
    setIsMyAttendanceModalOpen
  } = usePos();

  if (!isAttendanceEligible || isLoadingAttendance || activeShiftLog || hasClockedInToday || hasDismissedClockInPrompt) {
    return null;
  }

  const handleQuickClockIn = async () => {
    triggerHaptic('medium');
    await clockInShift();
  };

  return (
    <div
      role="region"
      aria-label="Gợi ý chấm công vào ca"
      data-testid="attendance-prompt-banner"
      className="mx-4 mt-1 mb-2 p-3 rounded-2xl bg-[#EAF5ED] border border-[#BBE3C8] shadow-xs flex items-center justify-between gap-2.5 animate-fadeIn"
    >
      <button
        type="button"
        onClick={() => setIsMyAttendanceModalOpen(true)}
        className="flex items-center gap-2.5 min-w-0 flex-1 text-left cursor-pointer"
      >
        <div className="w-9 h-9 rounded-xl bg-[#214E34] text-white flex items-center justify-center shrink-0 shadow-2xs">
          <Clock className="w-4 h-4" aria-hidden="true" />
        </div>
        <div className="min-w-0">
          <p className="text-xs font-black text-[#1E3D29] leading-tight truncate">
            Chưa chấm công vào ca hôm nay
          </p>
          <p className="text-[11px] font-medium text-[#2E5E3F] truncate mt-0.5">
            Bấm Vào ca để ghi nhận giờ làm việc
          </p>
        </div>
      </button>

      <div className="flex items-center gap-1.5 shrink-0">
        <button
          type="button"
          data-testid="banner-clock-in-btn"
          onClick={handleQuickClockIn}
          disabled={isAttendanceBusy}
          className="min-h-[38px] px-3 py-1.5 rounded-xl bg-[#214E34] hover:bg-[#193d28] active:scale-95 text-white text-xs font-black flex items-center gap-1.5 transition-all cursor-pointer disabled:opacity-60"
        >
          <LogIn className="w-3.5 h-3.5" aria-hidden="true" />
          <span>{isAttendanceBusy ? 'Đang lưu...' : 'Vào ca'}</span>
        </button>
        <button
          type="button"
          data-testid="banner-dismiss-btn"
          onClick={dismissClockInPrompt}
          aria-label="Để sau"
          title="Để sau"
          className="min-w-[36px] min-h-[36px] rounded-xl bg-white/80 hover:bg-white text-[#2E5E3F] flex items-center justify-center transition-colors cursor-pointer"
        >
          <X className="w-4 h-4" />
        </button>
      </div>
    </div>
  );
}
