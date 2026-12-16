import React, { useState, useEffect } from 'react';
import {
  ChevronDown,
  ChevronUp,
  CheckCircle2,
  Settings2,
  RotateCcw
} from 'lucide-react';
import { getStaffInitials } from '../../utils/router';
import { formatVND } from '../../utils/currency';
import {
  PAY_TYPES,
  PAY_TYPE_UNITS,
  formatDurationMinutes
} from '../../utils/payrollEngine';

const ROLE_BADGES = {
  staff: 'Thu ngân',
  barista: 'Pha chế'
};

/**
 * Thẻ lương tối giản mở rộng được cho từng nhân viên (CHỈ Admin/Manager).
 */
export default function PayrollSummaryCard({
  row,
  isPeriodClosed,
  isSaving,
  onSaveItem,
  onEditCompensation
}) {
  const [isExpanded, setIsExpanded] = useState(false);
  const [bonusAmount, setBonusAmount] = useState(row.bonusAmount || 0);
  const [deductionAmount, setDeductionAmount] = useState(row.deductionAmount || 0);
  const [advanceAmount, setAdvanceAmount] = useState(row.advanceAmount || 0);
  const [note, setNote] = useState(row.note || '');

  useEffect(() => {
    setBonusAmount(row.bonusAmount || 0);
    setDeductionAmount(row.deductionAmount || 0);
    setAdvanceAmount(row.advanceAmount || 0);
    setNote(row.note || '');
  }, [row.bonusAmount, row.deductionAmount, row.advanceAmount, row.note]);

  const rawDraftNet =
    row.grossSalary +
    (Number(bonusAmount) || 0) -
    (Number(deductionAmount) || 0) -
    (Number(advanceAmount) || 0);
  const draftNetSalary = Math.max(0, rawDraftNet);
  const isPaid = row.paymentStatus === 'paid';

  const unitShort = PAY_TYPE_UNITS[row.payType]?.replace('đ/', '') || 'giờ';
  const formulaText =
    row.payType === PAY_TYPES.PER_SHIFT
      ? `${row.validShifts} ca × ${formatVND(row.baseRate)}`
      : row.payType === PAY_TYPES.MONTHLY
      ? `${row.workedDays}/${row.standardMonthlyDays} ngày × ${formatVND(row.baseRate)}`
      : `${formatDurationMinutes(row.validMinutes)} × ${formatVND(row.baseRate)}/${unitShort}`;

  const handleAction = (nextStatus) => {
    onSaveItem?.({
      userId: row.staff.id,
      payType: row.payType,
      rateSnapshot: row.baseRate,
      totalShifts: row.validShifts,
      totalMinutes: row.validMinutes,
      grossSalary: row.grossSalary,
      bonusAmount: Math.max(0, Number(bonusAmount) || 0),
      deductionAmount: Math.max(0, Number(deductionAmount) || 0),
      advanceAmount: Math.max(0, Number(advanceAmount) || 0),
      netSalary: draftNetSalary,
      paymentStatus: nextStatus,
      note: note.trim()
    });
  };

  return (
    <div
      data-testid={`payroll-card-${row.staff.id}`}
      className="rounded-2xl bg-white border border-gray-100 shadow-2xs overflow-hidden"
    >
      {/* Dòng chính tối giản */}
      <button
        type="button"
        onClick={() => setIsExpanded((prev) => !prev)}
        aria-expanded={isExpanded}
        className="w-full px-3.5 py-3 flex items-center justify-between gap-2.5 text-left hover:bg-gray-50/70 transition-colors cursor-pointer"
      >
        <div className="flex items-center gap-2.5 min-w-0 flex-1">
          <div className="w-9 h-9 rounded-full bg-[#EAF5ED] text-[#214E34] border border-[#BBE3C8] flex items-center justify-center font-black text-xs shrink-0 overflow-hidden">
            {row.staff.avatarUrl ? (
              <img src={row.staff.avatarUrl} alt={row.staff.name} className="w-full h-full object-cover" />
            ) : (
              getStaffInitials(row.staff.name)
            )}
          </div>
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-1.5">
              <h4 className="text-xs font-black text-gray-900 truncate">{row.staff.name}</h4>
              <span className="text-[10px] font-bold text-gray-400 shrink-0">
                {ROLE_BADGES[row.staff.role] || 'NV'}
              </span>
            </div>
            <p className="text-[11px] text-gray-500 font-semibold mt-0.5 tabular-nums truncate">
              {row.validShifts} ca • {formatDurationMinutes(row.validMinutes)}
              {row.baseRate <= 0 && <span className="text-amber-600"> • Chưa cài giá</span>}
            </p>
          </div>
        </div>

        <div className="text-right shrink-0 flex items-center gap-2">
          <div>
            <p
              data-testid={`payroll-net-${row.staff.id}`}
              className="text-sm font-black text-[#214E34] tabular-nums leading-tight"
            >
              {formatVND(draftNetSalary)}
            </p>
            <span
              className={`inline-block mt-0.5 px-2 py-0.2 rounded-full text-[10px] font-extrabold ${
                isPaid
                  ? 'bg-[#E2F6EA] text-[#1A7C49]'
                  : 'bg-amber-50 text-amber-800'
              }`}
            >
              {isPaid ? 'Đã trả' : 'Chưa trả'}
            </span>
          </div>
          {isExpanded ? (
            <ChevronUp className="w-4 h-4 text-gray-400" />
          ) : (
            <ChevronDown className="w-4 h-4 text-gray-400" />
          )}
        </div>
      </button>

      {/* Chi tiết mở rộng gọn gàng */}
      {isExpanded && (
        <div className="px-3.5 pb-3.5 pt-2.5 border-t border-gray-100 bg-[#FAFDFB] space-y-2.5">
          {/* Công thức + nút đổi đơn giá */}
          <div className="flex items-center justify-between gap-2 text-xs">
            <span className="text-gray-600 font-semibold tabular-nums truncate">
              {formulaText} = <strong className="text-gray-900">{formatVND(row.grossSalary)}</strong>
            </span>
            <button
              type="button"
              onClick={() => onEditCompensation?.(row.staff.id)}
              className="px-2 py-1 rounded-lg bg-[#EAF5ED] hover:bg-[#DCF0E2] text-[#214E34] text-[11px] font-bold flex items-center gap-1 shrink-0 cursor-pointer"
            >
              <Settings2 className="w-3 h-3" aria-hidden="true" />
              <span>{row.baseRate > 0 ? 'Đổi giá' : 'Cài giá'}</span>
            </button>
          </div>

          {/* 3 ô Thưởng / Phạt / Ứng */}
          <div className="grid grid-cols-3 gap-2">
            <label className="space-y-0.5">
              <span className="text-[10px] font-bold text-emerald-800">Thưởng (+)</span>
              <input
                type="number"
                inputMode="numeric"
                min={0}
                step={10000}
                disabled={isPeriodClosed}
                value={bonusAmount}
                onChange={(e) => setBonusAmount(Math.max(0, Number(e.target.value) || 0))}
                className="w-full h-9 px-2 rounded-xl bg-white border border-gray-200 text-xs font-bold text-emerald-800 tabular-nums disabled:bg-gray-100"
              />
            </label>
            <label className="space-y-0.5">
              <span className="text-[10px] font-bold text-rose-800">Phạt (-)</span>
              <input
                type="number"
                inputMode="numeric"
                min={0}
                step={10000}
                disabled={isPeriodClosed}
                value={deductionAmount}
                onChange={(e) => setDeductionAmount(Math.max(0, Number(e.target.value) || 0))}
                className="w-full h-9 px-2 rounded-xl bg-white border border-gray-200 text-xs font-bold text-rose-700 tabular-nums disabled:bg-gray-100"
              />
            </label>
            <label className="space-y-0.5">
              <span className="text-[10px] font-bold text-amber-800">Ứng (-)</span>
              <input
                type="number"
                inputMode="numeric"
                min={0}
                step={10000}
                disabled={isPeriodClosed}
                value={advanceAmount}
                onChange={(e) => setAdvanceAmount(Math.max(0, Number(e.target.value) || 0))}
                className="w-full h-9 px-2 rounded-xl bg-white border border-gray-200 text-xs font-bold text-amber-800 tabular-nums disabled:bg-gray-100"
              />
            </label>
          </div>

          {rawDraftNet < 0 && (
            <p className="text-[11px] font-semibold text-rose-700">
              Khấu trừ vượt lương công ({formatVND(rawDraftNet)}); thực lĩnh tính 0đ.
            </p>
          )}

          <input
            type="text"
            disabled={isPeriodClosed}
            value={note}
            onChange={(e) => setNote(e.target.value)}
            placeholder="Ghi chú..."
            maxLength={160}
            className="w-full h-9 px-3 rounded-xl bg-white border border-gray-200 text-xs font-medium text-gray-800 disabled:bg-gray-100"
          />

          {!isPeriodClosed && (
            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                disabled={isSaving}
                onClick={() => handleAction(isPaid ? 'paid' : 'unpaid')}
                className="min-h-[40px] rounded-xl bg-white border border-gray-200 hover:bg-gray-50 text-gray-800 text-xs font-bold cursor-pointer disabled:opacity-60"
              >
                Lưu
              </button>

              {isPaid ? (
                <button
                  type="button"
                  disabled={isSaving}
                  onClick={() => handleAction('unpaid')}
                  className="min-h-[40px] rounded-xl bg-amber-50 border border-amber-200 hover:bg-amber-100 text-amber-900 text-xs font-black flex items-center justify-center gap-1 cursor-pointer disabled:opacity-60"
                >
                  <RotateCcw className="w-3.5 h-3.5" />
                  <span>Chưa trả</span>
                </button>
              ) : (
                <button
                  type="button"
                  disabled={isSaving}
                  data-testid={`mark-paid-btn-${row.staff.id}`}
                  onClick={() => handleAction('paid')}
                  className="min-h-[40px] rounded-xl bg-[#214E34] hover:bg-[#193d28] text-white text-xs font-black flex items-center justify-center gap-1 cursor-pointer disabled:opacity-60"
                >
                  <CheckCircle2 className="w-3.5 h-3.5" />
                  <span>Đã trả</span>
                </button>
              )}
            </div>
          )}
        </div>
      )}
    </div>
  );
}
