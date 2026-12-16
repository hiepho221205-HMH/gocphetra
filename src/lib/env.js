/**
 * Lightweight Environment & Storage Scoping Helper (Zero runtime dependencies)
 * Keeps Vite chunks decoupled while isolating Staging/Test from Production.
 */

function readEnvVar(name) {
  if (typeof import.meta !== 'undefined' && import.meta.env && import.meta.env[name]) {
    return String(import.meta.env[name]).trim();
  }
  if (typeof process !== 'undefined' && process.env && process.env[name]) {
    return String(process.env[name]).trim();
  }
  return '';
}

function readViteMode() {
  if (typeof import.meta !== 'undefined' && import.meta.env && import.meta.env.MODE) {
    return String(import.meta.env.MODE).trim().toLowerCase();
  }
  if (typeof process !== 'undefined' && process.env && process.env.APP_ENV) {
    return String(process.env.APP_ENV).trim().toLowerCase();
  }
  return '';
}

export function extractSupabaseProjectRef(url) {
  if (!url || typeof url !== 'string') return '';
  const match = url.match(/^https?:\/\/([a-z0-9-]+)\.supabase\.co/i);
  return match ? match[1] : '';
}

const explicitAppEnv = readEnvVar('VITE_APP_ENV').toLowerCase();
const viteMode = readViteMode();

export const appEnv =
  explicitAppEnv ||
  (viteMode === 'staging' || viteMode === 'test' ? 'staging' : 'production');

export const isStagingEnv = appEnv === 'staging' || appEnv === 'test';

// Publishable Production endpoint fallback for static CI builds (Cloudflare Workers / GitHub Pages)
// where .env is gitignored. Strictly disabled in staging/test to guarantee 100% data isolation.
const PROD_FALLBACK_SUPABASE_URL = 'https://nbuulvdfxnmfdicbisxq.supabase.co';
const PROD_FALLBACK_SUPABASE_KEY = 'sb_publishable_vJl_5FekfssxNrqMn54gEQ_MlX4ZRKu';

export const supabaseUrl =
  readEnvVar('VITE_SUPABASE_URL') ||
  (!isStagingEnv ? PROD_FALLBACK_SUPABASE_URL : '');

export const supabaseKey =
  readEnvVar('VITE_SUPABASE_PUBLISHABLE_KEY') ||
  readEnvVar('VITE_SUPABASE_ANON_KEY') ||
  (!isStagingEnv ? PROD_FALLBACK_SUPABASE_KEY : '');

export const supabaseProjectRef = extractSupabaseProjectRef(supabaseUrl);

/**
 * Isolates browser storage keys (localStorage / IndexedDB) in Staging/Test
 * while preserving exact Production keys for existing store devices.
 */
export function scopeStorageKey(baseKey) {
  if (!isStagingEnv) return baseKey;
  const suffix = supabaseProjectRef || 'staging';
  return `${baseKey}_${suffix}`;
}
