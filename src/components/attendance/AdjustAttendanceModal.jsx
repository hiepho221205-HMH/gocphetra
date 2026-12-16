import React, { useState, useEffect } from 'react';
import { X, Clock, AlertTriangle, Check } from 'lucide-react';
import { VIETNAM_TIMEZONE } from '../../utils/dateTime';
import { calculateWorkedMinutes, formatDurationMinutes } from '../../utils/payrollEngine';

function toVietnamLocalInput(isoString) {
  if (!isoString) return '';
  const d = new Date(isoString);
  if (Number.isNaN(d.getTime())) return '';
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: VIETNAM_TIMEZONE,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false
  }).formatToParts(d);

  const get = (type) => parts.find((p) => p.type === type)?.value || '00';
  return `${get('year')}-${get('month')}-${get('day')}T${get('hour')}:${get('minute')}`;
}

function fromVietnamLocalInput(localValue) {
  if (!localValue) return null;
  // Gắn cố định offset +07:00 để khớp hoàn toàn múi giờ Việt Nam
  return `${localValue}:00+07:00`;
}

/**
 * Modal cho Admin/Manager bổ sung giờ ra (khi nhân viên quên bấm Tan ca) hoặc điều chỉnh giờ công.
 */
export default function AdjustAttendanceModal({ isOpen, log, staffName, onClose, onSave }) {
  const [clockInLocal, setClockInLocal] = useState('');
  const [clockOutLocal, setClockOutLocal] = useState('');
  const [reason, setReason] = useState('');
  const [error, setError] = useState('');
  const [isSaving, setIsSaving] = useState(false);

  useEffect(() => {
    if (!isOpen || !log) return;
    const inStr = toVietnamLocalInput(log.clockInAt);
    setClockInLocal(inStr);
    if (log.clockOutAt) {
      setClockOutLocal(toVietnamLocalInput(log.clockOutAt));
    } else if (log.clockInAt) {
      // Gợi ý mặc định +8 tiếng kể từ giờ vào khi nhân viên quên tan ca
      const suggestedOut = new Date(new Date(log.clockInAt).getTime() + 8 * 3600 * 1000).toISOString();
      setClockOutLocal(toVietnamLocalInput(suggestedOut));
    } else {
      setClockOutLocal('');
    }
    setReason(log.adjustedReason || (log.status === 'missing_checkout' ? 'Bổ sung giờ tan ca do nhân viên quên bấm' : ''));
    setError('');
  }, [isOpen, log]);

  useEffect(() => {
    if (!isOpen) return;
    const onKey = (e) => {
      if (e.key === 'Escape') onClose?.();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isOpen, onClose]);

  if (!isOpen || !log) return null;

  const previewInIso = fromVietnamLocalInput(clockInLocal);
  const previewOutIso = fromVietnamLocalInput(clockOutLocal);
  const previewMinutes = calculateWorkedMinutes(previewInIso, previewOutIso);

  const handleSubmit = async (e) => {
    e.preventDefault();
    const cleanReason = reason.trim();
    if (!clockInLocal || !clockOutLocal) {
      setError('Vui lòng chọn đầy đủ giờ vào ca và giờ tan ca.');
      return;
    }
    if (previewMinutes <= 0) {
      setError('Giờ tan ca phải lớn hơn giờ vào ca ít nhất 1 phút.');
      return;
    }
    if (!cleanReason) {
      setError('Vui lòng nhập lý do điều chỉnh để lưu lịch sử kiểm tra.');
      return;
    }

    setIsSaving(true);
    setError('');
    try {
      await onSave?.({
        logId: log.id,
        clockInAt: previewInIso,
        clockOutAt: previewOutIso,
        reason: cleanReason
      });
      onClose?.();
    } catch (err) {
      setError(err?.message || 'Không thể lưu điều chỉnh chấm công.');
    } finally {
      setIsSaving(false);
    }
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="adjust-attendance-title"
      data-testid="adjust-attendance-modal"
      className="fixed inset-0 z-50 bg-black/45 backdrop-blur-xs flex items-center justify-center p-4 animate-fadeIn"
      onClick={onClose}
    >
      <form
        onSubmit={handleSubmit}
        onClick={(e) => e.stopPropagation()}
        className="w-full max-w-md bg-white rounded-[26px] shadow-2xl border border-gray-100 overflow-hidden"
      >
        <div className="px-5 py-4 border-b border-gray-100 flex items-center justify-between gap-2">
          <div>
            <h3 id="adjust-attendance-title" className="text-sm font-black text-[#214E34]">
              {log.status === 'missing_checkout' ? 'Bổ sung giờ tan ca' : 'Điều chỉnh giờ chấm công'}
            </h3>
            <p className="text-[11px] font-semibold text-gray-500 mt-0.5">
              Nhân viên: {staffName || 'Nhân viên'}
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Đóng"
            className="touch-target w-9 h-9 rounded-xl bg-gray-100 hover:bg-gray-200 text-gray-700 flex items-center justify-center cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="p-5 space-y-3.5">
          {error && (
            <div role="alert" className="p-2.5 rounded-xl bg-rose-50 border border-rose-200 text-rose-800 text-xs font-semibold flex items-center gap-2">
              <AlertTriangle className="w-4 h-4 shrink-0" />
              <span>{error}</span>
            </div>
          )}

          <div className="space-y-1">
            <label htmlFor="adj-clock-in" className="text-[11px] font-bold text-gray-700">
              Ngày & Giờ vào ca (Giờ VN)
            </label>
            <input
              id="adj-clock-in"
              type="datetime-local"
              value={clockInLocal}
              onChange={(e) => setClockInLocal(e.target.value)}
              className="w-full h-11 px-3 rounded-xl bg-[#F5F7F8] border border-gray-200 text-xs font-bold text-gray-900 focus:bg-white focus:outline-none focus:border-[#214E34]"
            />
          </div>

          <div className="space-y-1">
            <label htmlFor="adj-clock-out" className="text-[11px] font-bold text-gray-700">
              Ngày & Giờ tan ca thực tế (Giờ VN)
            </label>
            <input
              id="adj-clock-out"
              type="datetime-local"
              value={clockOutLocal}
              onChange={(e) => setClockOutLocal(e.target.value)}
              className="w-full h-11 px-3 rounded-xl bg-[#F5F7F8] border border-gray-200 text-xs font-bold text-gray-900 focus:bg-white focus:outline-none focus:border-[#214E34]"
            />
          </div>

          <div className="p-3 rounded-2xl bg-[#EAF5ED] border border-[#C5EDD4] flex items-center justify-between">
            <span className="text-xs font-bold text-[#2E5E3F] flex items-center gap-1.5">
              <Clock className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Thời lượng công sau duyệt</span>
            </span>
            <span className="text-sm font-black text-[#1E3D29] tabular-nums">
              {formatDurationMinutes(previewMinutes)}
            </span>
          </div>

          <div className="space-y-1">
            <label htmlFor="adj-reason" className="text-[11px] font-bold text-gray-700">
              Lý do điều chỉnh (bắt buộc)
            </label>
            <textarea
              id="adj-reason"
              rows={2}
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              placeholder="Ví dụ: Quên bấm tan ca cuối ngày, đã đối chiếu camera quầy..."
              maxLength={200}
              className="w-full p-2.5 rounded-xl bg-[#F5F7F8] border border-gray-200 text-xs font-medium text-gray-900 focus:bg-white focus:outline-none focus:border-[#214E34] resize-none"
            />
          </div>
        </div>

        <div className="px-5 py-3.5 bg-gray-50 border-t border-gray-100 flex items-center gap-2">
          <button
            type="button"
            onClick={onClose}
            disabled={isSaving}
            className="flex-1 min-h-[44px] rounded-xl bg-white border border-gray-200 text-gray-700 text-xs font-bold hover:bg-gray-100 cursor-pointer"
          >
            Hủy bỏ
          </button>
          <button
            type="submit"
            disabled={isSaving}
            data-testid="confirm-adjust-attendance-btn"
            className="flex-1 min-h-[44px] rounded-xl bg-[#214E34] hover:bg-[#193d28] text-white text-xs font-black flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-60"
          >
            <Check className="w-4 h-4" />
            <span>{isSaving ? 'Đang duyệt...' : 'Duyệt & Lưu công'}</span>
          </button>
        </div>
      </form>
    </div>
  );
}
