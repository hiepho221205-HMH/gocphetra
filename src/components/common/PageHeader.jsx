import React, { useState, useEffect } from 'react';
import { usePos } from '../../store/PosContext';
import { User, Download, Settings, LogOut, LogIn, Clock, Calendar } from 'lucide-react';
import { triggerHaptic } from '../../utils/haptics';
import BluetoothStatusBadge from './BluetoothStatusBadge';
import { usePwaInstall } from '../../hooks/usePwaInstall';
import PwaInstallBanner from './PwaInstallBanner';
import { isStagingEnv, supabaseProjectRef } from '../../lib/env.js';
import { VIETNAM_TIMEZONE, formatShortDate, getVietnamTodayString } from '../../utils/dateTime';
import { calculateWorkedMinutes, formatDurationMinutes } from '../../utils/payrollEngine';

function formatHeaderClockIn(isoString) {
  if (!isoString) return '';
  const d = new Date(isoString);
  if (Number.isNaN(d.getTime())) return '';
  return new Intl.DateTimeFormat('vi-VN', {
    timeZone: VIETNAM_TIMEZONE,
    hour: '2-digit',
    minute: '2-digit',
    hour12: false
  }).format(d);
}

const TAB_CONFIG = {
  tables: {
    title: 'Sơ đồ bàn',
    subtitle: 'Quản lý trạng thái bàn & gọi món nhanh'
  },
  barista: {
    title: 'Quầy Bar',
    subtitle: 'Hàng đợi chế biến & tiến độ quầy bar'
  },
  barista_history: {
    title: 'Lịch sử pha chế',
    subtitle: 'Các đơn đã hoàn tất trong ca làm việc'
  },
  menu: {
    title: 'Thực đơn',
    subtitle: 'Quản lý món, phân loại danh mục & topping'
  },
  orders: {
    title: 'Đơn hàng',
    subtitle: 'Quản lý hóa đơn phục vụ & lịch sử'
  },
  reports: {
    title: 'Báo cáo',
    subtitle: 'Thống kê doanh thu & ca làm việc'
  }
};

/**
 * Shared Sticky PageHeader inspired by Foodgo design layout.
 * Features:
 * - Left: Big bold page title (26-28px #214E34) & subtitle (12-13px)
 * - Right: PWA Install Quick Action, Bluetooth Status Badge & Circular Avatar (48-52px)
 * - Persistent sticky positioning, safe-area aware, high-contrast, mobile-first 360-430px
 */
export default function PageHeader({ onOpenSettings, onOpenProfile }) {
  const {
    activeTab,
    settings,
    setActiveTab,
    currentUser,
    userProfiles,
    canAccessSettings,
    showToast,
    currentRole,
    logoutUser,
    logout,
    isAttendanceEligible,
    activeShiftLog,
    isAttendanceBusy,
    clockInShift,
    clockOutShift,
    setIsMyAttendanceModalOpen
  } = usePos();
  const [imageError, setImageError] = useState(false);
  const { isInstallable, isInstalled } = usePwaInstall();
  const [showInstallBanner, setShowInstallBanner] = useState(false);
  const [showProfileMenu, setShowProfileMenu] = useState(false);
  const [showShiftConfirm, setShowShiftConfirm] = useState(false);

  useEffect(() => {
    if (!showShiftConfirm) return;
    const onKey = (e) => {
      if (e.key === 'Escape') setShowShiftConfirm(false);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [showShiftConfirm]);

  const isBarista = currentUser?.role === 'barista' || currentRole === 'barista';
  let config = TAB_CONFIG[activeTab] || TAB_CONFIG.tables;
  if (isBarista && activeTab === 'tables') {
    config = {
      title: 'Sơ đồ bàn',
      subtitle: 'Vị trí các bàn đang chờ pha chế'
    };
  }
  const activeId = currentUser?.id;
  const userProfile = (activeId && userProfiles?.[activeId]) || currentUser || {};
  const avatarUrl = userProfile.avatarUrl || settings?.avatarUrl || null;
  const displayName = userProfile.name || currentUser?.name || settings?.currentCashier?.split('(')[0]?.trim() || 'Trần Mai';

  const handleAvatarClick = () => {
    triggerHaptic('light');
    setShowProfileMenu(true);
  };

  return (
    <>
      <header
        data-testid="shared-page-header"
        className="sticky top-0 z-20 backdrop-blur-md header-gradient-fade px-4 pt-[max(14px,env(safe-area-inset-top))] sm:pt-6 pb-2.5 shrink-0 transition-all duration-200"
      >
        <div className="flex items-center justify-between gap-3">
          {/* Left: Prominent Bold Page Title (Clean, Maximizing Screen Space, No Diacritic Clipping) */}
          <div className="flex-1 min-w-0 pr-1 py-0.5 flex items-center gap-2">
            <h1
              data-testid="page-header-title"
              className="text-[26px] font-black text-[#214E34] uppercase tracking-wide leading-tight truncate py-0.5 font-sans"
            >
              {config.title}
            </h1>
            {isStagingEnv && (
              <span
                data-testid="header-staging-badge"
                title={`Đang chạy môi trường TEST (${supabaseProjectRef || 'staging'})`}
                className="shrink-0 inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-amber-100 border border-amber-300 text-amber-900 text-[10px] font-black tracking-wide"
              >
                <span className="w-1.5 h-1.5 rounded-full bg-amber-500" />
                <span>TEST</span>
              </span>
            )}
          </div>

          {/* Right: Nút Vào ca -> Tan ca nhanh (chỉ Staff/Barista) + 3D Clay Capsule Dock */}
          <div className="flex items-center gap-1.5 shrink-0">
            {isAttendanceEligible && (
              <button
                type="button"
                data-testid="header-attendance-pill"
                disabled={isAttendanceBusy}
                onClick={() => {
                  triggerHaptic('light');
                  setShowShiftConfirm(true);
                }}
                aria-label={activeShiftLog ? `Tan ca (vào lúc ${formatHeaderClockIn(activeShiftLog.clockInAt)})` : 'Chấm công vào ca'}
                className={`min-h-[38px] px-2.5 py-1.5 rounded-full border text-[11.5px] font-black flex items-center gap-1.5 transition-all active:scale-95 cursor-pointer shadow-2xs focus-visible:ring-2 focus-visible:ring-[#214E34] ${
                  activeShiftLog
                    ? 'bg-rose-50 border-rose-200 text-rose-700 hover:bg-rose-100'
                    : 'bg-[#214E34] border-[#214E34] text-white hover:bg-[#193d28]'
                }`}
              >
                {activeShiftLog ? (
                  <>
                    <span aria-hidden="true" className="w-1.5 h-1.5 rounded-full bg-rose-500 animate-pulse shrink-0" />
                    <LogOut className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
                    <span>Tan ca</span>
                  </>
                ) : (
                  <>
                    <LogIn className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
                    <span>Vào ca</span>
                  </>
                )}
              </button>
            )}

            <div className="clay-capsule flex items-center p-1 gap-1 shrink-0">
            <BluetoothStatusBadge compact={true} />

            <div className="w-[1px] h-3.5 bg-emerald-900/10 mx-0.5" />

            <button
              type="button"
              onClick={handleAvatarClick}
              aria-label={`Xem hồ sơ ${displayName}`}
              data-testid="header-avatar-button"
              className="relative shrink-0 w-[34px] h-[34px] rounded-full p-[1.5px] bg-gradient-to-tr from-[#D4E8DB] via-[#E8F5EE] to-[#D4E8DB] ring-1 ring-[#D4E8DB]/80 hover:ring-[#214E34]/30 active:scale-95 transition-all duration-150 shadow-[0_2px_6px_rgba(160,175,200,0.35)] cursor-pointer focus:outline-none focus:ring-2 focus:ring-[#214E34]"
            >
              <div className="w-full h-full rounded-full overflow-hidden bg-[#EBF5ED] flex items-center justify-center">
                {avatarUrl && !imageError ? (
                  <img
                    src={avatarUrl}
                    alt={displayName}
                    onError={() => setImageError(true)}
                    className="w-full h-full object-cover"
                  />
                ) : (
                  <div className="w-full h-full bg-[#EBF5ED] text-[#214E34] flex items-center justify-center font-bold">
                    <User className="w-4 h-4 text-[#214E34] stroke-[2.2]" />
                  </div>
                )}
              </div>

              {/* Online status indicator dot */}
              <span
                aria-hidden="true"
                className="absolute bottom-0 right-0 w-2.5 h-2.5 bg-[#009E78] rounded-full border border-white shadow-xs"
              />
            </button>
          </div>
          </div>
        </div>
      </header>

      {/* Hộp xác nhận nhanh Vào ca / Tan ca (1 chạm, chống bấm nhầm) */}
      {isAttendanceEligible && showShiftConfirm && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label={activeShiftLog ? 'Xác nhận tan ca' : 'Xác nhận vào ca'}
          data-testid="header-shift-confirm-modal"
          className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4 animate-fadeIn"
          onClick={() => setShowShiftConfirm(false)}
        >
          <div
            onClick={(e) => e.stopPropagation()}
            className="w-full max-w-xs bg-white rounded-[24px] p-4 shadow-2xl border border-gray-100 space-y-3.5 animate-slideDown"
          >
            <div className="space-y-1">
              <h3 className="text-sm font-black text-gray-900">
                {activeShiftLog ? 'Xác nhận Tan ca?' : 'Xác nhận Vào ca?'}
              </h3>
              {activeShiftLog ? (
                <p className="text-xs text-gray-600 font-semibold tabular-nums">
                  Vào lúc {formatHeaderClockIn(activeShiftLog.clockInAt)} • Đã làm{' '}
                  {formatDurationMinutes(
                    calculateWorkedMinutes(activeShiftLog.clockInAt, new Date().toISOString())
                  )}
                </p>
              ) : (
                <p className="text-xs text-gray-600 font-semibold">
                  {formatShortDate(getVietnamTodayString())} • {(userProfile.shiftName || currentUser?.shiftName || 'Ca Sáng').split('(')[0].trim()}
                </p>
              )}
            </div>

            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                onClick={() => setShowShiftConfirm(false)}
                disabled={isAttendanceBusy}
                className="min-h-[42px] rounded-xl bg-gray-100 hover:bg-gray-200 text-gray-700 text-xs font-bold cursor-pointer"
              >
                Hủy
              </button>
              <button
                type="button"
                data-testid={activeShiftLog ? 'header-confirm-clockout-btn' : 'header-confirm-clockin-btn'}
                disabled={isAttendanceBusy}
                onClick={async () => {
                  triggerHaptic('medium');
                  const res = activeShiftLog ? await clockOutShift?.() : await clockInShift?.();
                  if (res?.ok) setShowShiftConfirm(false);
                }}
                className={`min-h-[42px] rounded-xl text-white text-xs font-black flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-60 ${
                  activeShiftLog
                    ? 'bg-rose-600 hover:bg-rose-700'
                    : 'bg-[#214E34] hover:bg-[#193d28]'
                }`}
              >
                {activeShiftLog ? <LogOut className="w-3.5 h-3.5" /> : <LogIn className="w-3.5 h-3.5" />}
                <span>
                  {isAttendanceBusy ? 'Đang lưu...' : activeShiftLog ? 'Tan ca' : 'Vào ca'}
                </span>
              </button>
            </div>

            <button
              type="button"
              data-testid="header-open-calendar-btn"
              onClick={() => {
                setShowShiftConfirm(false);
                setIsMyAttendanceModalOpen?.(true);
              }}
              className="w-full py-2 rounded-xl text-[11.5px] font-bold text-[#214E34] hover:bg-[#EAF5ED] flex items-center justify-center gap-1.5 transition-colors cursor-pointer"
            >
              <Calendar className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Xem lịch chấm công</span>
            </button>
          </div>
        </div>
      )}

      {/* PWA Install Sheet Modal */}
      <PwaInstallBanner
        isOpen={showInstallBanner}
        onClose={() => setShowInstallBanner(false)}
      />

      {/* Profile & Fast Logout Modal Popover */}
      {showProfileMenu && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Hồ sơ tài khoản"
          data-testid="header-profile-menu-backdrop"
          className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-start justify-end p-4 pt-16 sm:pt-20 animate-fadeIn"
          onClick={() => setShowProfileMenu(false)}
        >
          <div
            onClick={(e) => e.stopPropagation()}
            className="bg-white rounded-3xl p-4 w-72 shadow-2xl border border-gray-100 space-y-3.5 animate-slideDown"
          >
            {/* Header User Card */}
            <div className="flex items-center gap-3 pb-3 border-b border-gray-100">
              <div className="w-12 h-12 rounded-full overflow-hidden bg-[#EBF5ED] flex items-center justify-center shrink-0 border-2 border-emerald-500/20">
                {avatarUrl && !imageError ? (
                  <img src={avatarUrl} alt={displayName} className="w-full h-full object-cover" />
                ) : (
                  <User className="w-6 h-6 text-[#214E34]" />
                )}
              </div>
              <div className="min-w-0 flex-1">
                <h4 className="font-black text-sm text-gray-900 truncate">{displayName}</h4>
                <span className="inline-block mt-0.5 px-2 py-0.5 rounded-full text-[10px] font-black uppercase tracking-wider bg-emerald-50 text-emerald-800 border border-emerald-200">
                  {currentRole === 'barista' ? 'Pha chế (Barista)' : currentRole === 'admin' ? 'Quản trị viên' : currentRole === 'manager' ? 'Cửa hàng trưởng' : 'Thu ngân'}
                </span>
                <p className="text-[11px] text-gray-400 truncate mt-0.5">{userProfile.email || currentUser?.email || 'Nội bộ GÓC POS'}</p>
              </div>
            </div>

            {/* Quick Action Buttons */}
            <div className="space-y-1.5 pt-0.5">
              {isAttendanceEligible && (
                <button
                  type="button"
                  data-testid="profile-menu-attendance-btn"
                  onClick={() => {
                    triggerHaptic('light');
                    setShowProfileMenu(false);
                    setIsMyAttendanceModalOpen?.(true);
                  }}
                  className="w-full py-2.5 px-3 rounded-xl bg-[#EAF5ED] hover:bg-[#DCF0E2] text-[#214E34] text-xs font-bold flex items-center justify-between gap-2 transition-colors cursor-pointer"
                >
                  <span className="flex items-center gap-2">
                    <Clock className="w-4 h-4 text-[#214E34]" aria-hidden="true" />
                    <span>Chấm công của tôi</span>
                  </span>
                  <span
                    className={`px-2 py-0.5 rounded-full text-[10px] font-black ${
                      activeShiftLog
                        ? 'bg-emerald-600 text-white'
                        : 'bg-white text-amber-700 border border-amber-200'
                    }`}
                  >
                    {activeShiftLog ? formatHeaderClockIn(activeShiftLog.clockInAt) : 'Chưa vào'}
                  </span>
                </button>
              )}

              {isInstallable && !isInstalled && (
                <button
                  type="button"
                  data-testid="header-pwa-install-button"
                  onClick={() => {
                    triggerHaptic('medium');
                    setShowProfileMenu(false);
                    setShowInstallBanner(true);
                  }}
                  className="w-full py-2.5 px-3 rounded-xl bg-emerald-50 hover:bg-emerald-100 text-[#214E34] text-xs font-bold flex items-center gap-2 transition-colors cursor-pointer"
                >
                  <Download className="w-4 h-4 text-[#214E34]" />
                  <span>Cài đặt ứng dụng GÓC POS (PWA)</span>
                </button>
              )}

              {canAccessSettings && (
                <button
                  type="button"
                  data-testid="profile-menu-settings-btn"
                  onClick={() => {
                    setShowProfileMenu(false);
                    if (onOpenProfile) onOpenProfile();
                    else if (onOpenSettings) onOpenSettings();
                    else setActiveTab('settings');
                  }}
                  className="w-full py-2.5 px-3 rounded-xl bg-gray-50 hover:bg-emerald-50 text-gray-700 hover:text-emerald-900 text-xs font-bold flex items-center gap-2 transition-colors cursor-pointer"
                >
                  <Settings className="w-4 h-4 text-gray-500" />
                  <span>Cài đặt & Hồ sơ</span>
                </button>
              )}

              <button
                type="button"
                data-testid="header-logout-button"
                onClick={async () => {
                  triggerHaptic('warning');
                  setShowProfileMenu(false);
                  if (typeof logoutUser === 'function') {
                    await logoutUser();
                  } else if (typeof logout === 'function') {
                    await logout();
                  }
                }}
                className="w-full py-2.5 px-3 rounded-xl bg-rose-50 hover:bg-rose-100 text-rose-700 text-xs font-bold flex items-center gap-2 transition-colors cursor-pointer"
              >
                <LogOut className="w-4 h-4 text-rose-600" />
                <span>Đăng xuất ca làm việc</span>
              </button>
            </div>
          </div>
        </div>
      )}
    </>
  );
}
