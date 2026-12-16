import React from 'react';
import { PAY_TYPES, PAY_TYPE_LABELS, PAY_TYPE_UNITS } from '../../utils/payrollEngine';

const PAY_TYPE_OPTIONS = [
  { id: PAY_TYPES.HOURLY, label: PAY_TYPE_LABELS.hourly },
  { id: PAY_TYPES.PER_SHIFT, label: PAY_TYPE_LABELS.per_shift },
  { id: PAY_TYPES.MONTHLY, label: PAY_TYPE_LABELS.monthly }
];

/**
 * Form section tối giản cho Cấu hình định mức lương nhân viên (CHỈ Admin/Manager).
 */
export default function StaffCompensationFields({
  payType = PAY_TYPES.HOURLY,
  baseRate = 0,
  standardMonthlyDays = 26,
  compact = false,
  onChangePayType,
  onChangeBaseRate,
  onChangeStandardMonthlyDays
}) {
  const unitLabel = PAY_TYPE_UNITS[payType] || 'đ/giờ';

  const content = (
    <div data-testid="staff-compensation-card" className="space-y-3">
      {/* 3 nút chọn hình thức lương */}
      <div className="grid grid-cols-3 gap-1.5 p-1 rounded-xl bg-gray-100">
        {PAY_TYPE_OPTIONS.map((opt) => {
          const isSelected = payType === opt.id;
          return (
            <button
              key={opt.id}
              type="button"
              data-testid={`pay-type-${opt.id}`}
              onClick={() => onChangePayType?.(opt.id)}
              className={`min-h-[38px] rounded-lg text-xs font-black transition-all cursor-pointer ${
                isSelected
                  ? 'bg-[#214E34] text-white shadow-2xs'
                  : 'text-gray-600 hover:text-gray-900'
              }`}
            >
              {opt.label}
            </button>
          );
        })}
      </div>

      {/* Nhập mức lương VNĐ */}
      <div className={payType === PAY_TYPES.MONTHLY ? 'grid grid-cols-2 gap-2' : ''}>
        <label className="block space-y-1">
          <span className="text-[11px] font-bold text-gray-600">Mức lương ({unitLabel})</span>
          <input
            id="staff-base-rate"
            type="number"
            inputMode="numeric"
            min={0}
            step={1000}
            data-testid="input-staff-base-rate"
            value={baseRate === '' ? '' : Number(baseRate) || 0}
            onChange={(e) => {
              const raw = e.target.value;
              onChangeBaseRate?.(raw === '' ? '' : Math.max(0, Number(raw) || 0));
            }}
            placeholder={payType === PAY_TYPES.HOURLY ? '30000' : payType === PAY_TYPES.PER_SHIFT ? '220000' : '7500000'}
            className="w-full h-11 px-3 bg-[#F5F7F8] border border-gray-200 rounded-xl focus:bg-white focus:outline-none focus:border-[#214E34] text-sm font-black text-gray-900 tabular-nums"
          />
        </label>

        {payType === PAY_TYPES.MONTHLY && (
          <label className="block space-y-1">
            <span className="text-[11px] font-bold text-gray-600">Ngày công chuẩn</span>
            <input
              id="staff-monthly-days"
              type="number"
              inputMode="numeric"
              min={1}
              max={31}
              data-testid="input-staff-monthly-days"
              value={standardMonthlyDays}
              onChange={(e) => {
                const val = Math.min(31, Math.max(1, Number(e.target.value) || 26));
                onChangeStandardMonthlyDays?.(val);
              }}
              className="w-full h-11 px-3 bg-[#F5F7F8] border border-gray-200 rounded-xl focus:bg-white focus:outline-none focus:border-[#214E34] text-sm font-black text-gray-900 tabular-nums"
            />
          </label>
        )}
      </div>
    </div>
  );

  if (compact) return content;

  return (
    <div className="p-4 rounded-[20px] bg-white border border-gray-100 shadow-2xs space-y-2.5">
      <h4 className="text-xs font-black text-gray-900 uppercase tracking-wider">Định mức lương</h4>
      {content}
    </div>
  );
}
