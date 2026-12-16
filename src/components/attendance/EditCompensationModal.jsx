import React, { useState, useEffect } from 'react';
import { X, AlertTriangle } from 'lucide-react';
import StaffCompensationFields from './StaffCompensationFields';
import { PAY_TYPES } from '../../utils/payrollEngine';

/**
 * Modal cài / đổi định mức lương tối giản ngay trong Bảng lương (CHỈ Admin/Manager).
 */
export default function EditCompensationModal({
  isOpen,
  staff,
  compensation,
  onClose,
  onSave
}) {
  const [payType, setPayType] = useState(PAY_TYPES.HOURLY);
  const [baseRate, setBaseRate] = useState(30000);
  const [standardMonthlyDays, setStandardMonthlyDays] = useState(26);
  const [error, setError] = useState('');
  const [isSaving, setIsSaving] = useState(false);

  useEffect(() => {
    if (!isOpen || !staff) return;
    setPayType(compensation?.payType || PAY_TYPES.HOURLY);
    setBaseRate(compensation?.baseRate ?? 30000);
    setStandardMonthlyDays(compensation?.standardMonthlyDays || 26);
    setError('');
  }, [isOpen, staff, compensation]);

  useEffect(() => {
    if (!isOpen) return;
    const onKey = (e) => {
      if (e.key === 'Escape') onClose?.();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isOpen, onClose]);

  if (!isOpen || !staff) return null;

  const handleSubmit = async (e) => {
    e.preventDefault();
    const numericRate = Number(baseRate);
    if (!Number.isFinite(numericRate) || numericRate < 0) {
      setError('Mức lương không hợp lệ.');
      return;
    }

    setIsSaving(true);
    setError('');
    try {
      await onSave?.({
        userId: staff.id,
        payType,
        baseRate: Math.round(numericRate),
        standardMonthlyDays: Math.max(1, Math.min(31, Number(standardMonthlyDays) || 26))
      });
      onClose?.();
    } catch (err) {
      setError(err?.message || 'Không thể lưu định mức lương.');
    } finally {
      setIsSaving(false);
    }
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="edit-compensation-title"
      data-testid="edit-compensation-modal"
      className="fixed inset-0 z-50 bg-black/45 backdrop-blur-xs flex items-center justify-center p-4 animate-fadeIn"
      onClick={onClose}
    >
      <form
        onSubmit={handleSubmit}
        onClick={(e) => e.stopPropagation()}
        className="w-full max-w-sm bg-white rounded-[24px] p-4 shadow-2xl border border-gray-100 space-y-3.5"
      >
        <div className="flex items-center justify-between gap-2">
          <div className="min-w-0">
            <h3 id="edit-compensation-title" className="text-sm font-black text-gray-900 truncate">
              {staff.name}
            </h3>
            <p className="text-[11px] font-semibold text-gray-500">Định mức lương</p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Đóng"
            className="touch-target w-8 h-8 rounded-xl bg-gray-100 hover:bg-gray-200 text-gray-700 flex items-center justify-center cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {error && (
          <div role="alert" className="p-2.5 rounded-xl bg-rose-50 border border-rose-200 text-rose-800 text-xs font-semibold flex items-center gap-2">
            <AlertTriangle className="w-4 h-4 shrink-0" />
            <span>{error}</span>
          </div>
        )}

        <StaffCompensationFields
          compact
          payType={payType}
          baseRate={baseRate}
          standardMonthlyDays={standardMonthlyDays}
          onChangePayType={setPayType}
          onChangeBaseRate={setBaseRate}
          onChangeStandardMonthlyDays={setStandardMonthlyDays}
        />

        <div className="grid grid-cols-2 gap-2 pt-1">
          <button
            type="button"
            onClick={onClose}
            disabled={isSaving}
            className="min-h-[42px] rounded-xl bg-gray-100 hover:bg-gray-200 text-gray-700 text-xs font-bold cursor-pointer"
          >
            Hủy
          </button>
          <button
            type="submit"
            disabled={isSaving}
            data-testid="confirm-save-compensation-btn"
            className="min-h-[42px] rounded-xl bg-[#214E34] hover:bg-[#193d28] text-white text-xs font-black cursor-pointer disabled:opacity-60"
          >
            {isSaving ? 'Đang lưu...' : 'Lưu'}
          </button>
        </div>
      </form>
    </div>
  );
}
