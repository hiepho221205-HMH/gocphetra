/**
 * Tactile / Haptic Feedback Utility
 * Uses Capacitor Haptics on native iOS and falls back to Web Vibration API.
 */
import { Capacitor } from '@capacitor/core';
import { Haptics, ImpactStyle, NotificationType } from '@capacitor/haptics';

export async function triggerHaptic(type = 'light', deps = {}) {
  const isNative = deps.isNativePlatform ?? (() => Capacitor?.isNativePlatform?.() ?? false);
  const hapticsPlugin = deps.Haptics ?? Haptics;

  if (isNative()) {
    try {
      switch (type) {
        case 'light':
          await hapticsPlugin.impact({ style: ImpactStyle.Light });
          return;
        case 'medium':
          await hapticsPlugin.impact({ style: ImpactStyle.Medium });
          return;
        case 'heavy':
          await hapticsPlugin.impact({ style: ImpactStyle.Heavy });
          return;
        case 'success':
          await hapticsPlugin.notification({ type: NotificationType.Success });
          return;
        case 'warning':
          await hapticsPlugin.notification({ type: NotificationType.Warning });
          return;
        case 'error':
          await hapticsPlugin.notification({ type: NotificationType.Error });
          return;
        default:
          await hapticsPlugin.impact({ style: ImpactStyle.Light });
          return;
      }
    } catch {
      // Ignore native haptics errors
    }
    return;
  }

  if (typeof window === 'undefined' || !('vibrate' in navigator)) {
    return;
  }

  try {
    switch (type) {
      case 'light':
        navigator.vibrate(10);
        break;
      case 'medium':
        navigator.vibrate(20);
        break;
      case 'heavy':
        navigator.vibrate(35);
        break;
      case 'success':
        navigator.vibrate([12, 40, 15]);
        break;
      case 'warning':
        navigator.vibrate([20, 60, 20]);
        break;
      case 'error':
        navigator.vibrate([30, 50, 30, 50, 40]);
        break;
      default:
        if (typeof type === 'number' || Array.isArray(type)) {
          navigator.vibrate(type);
        } else {
          navigator.vibrate(12);
        }
        break;
    }
  } catch {
    // Ignore unsupported browser permission issues
  }
}
