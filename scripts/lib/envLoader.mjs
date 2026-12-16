import fs from 'fs';
import path from 'path';

export function parseEnvFile(filePath) {
  const vars = {};
  if (!fs.existsSync(filePath)) return vars;

  const content = fs.readFileSync(filePath, 'utf8');
  for (const line of content.split('\n')) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) continue;
    const eqIdx = trimmed.indexOf('=');
    if (eqIdx <= 0) continue;
    const key = trimmed.slice(0, eqIdx).trim();
    let val = trimmed.slice(eqIdx + 1).trim();
    if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
      val = val.slice(1, -1);
    }
    vars[key] = val;
  }
  return vars;
}

export function resolveEnvMode(argv = process.argv.slice(2)) {
  const envFlagIdx = argv.findIndex((arg) => arg === '--env' || arg === '--mode');
  if (envFlagIdx >= 0 && argv[envFlagIdx + 1]) {
    return argv[envFlagIdx + 1].trim().toLowerCase();
  }
  const inlineFlag = argv.find((arg) => arg.startsWith('--env=') || arg.startsWith('--mode='));
  if (inlineFlag) {
    return inlineFlag.split('=')[1].trim().toLowerCase();
  }
  if (process.env.APP_ENV) {
    return String(process.env.APP_ENV).trim().toLowerCase();
  }
  return 'production';
}

export function loadEnvByMode(mode = 'production', cwd = process.cwd()) {
  const normalized = mode === 'test' ? 'staging' : mode;
  const candidateFiles =
    normalized === 'staging'
      ? ['.env.staging', '.env.staging.local']
      : ['.env', '.env.local'];

  const loadedFiles = [];
  const merged = {};

  for (const relPath of candidateFiles) {
    const absPath = path.resolve(cwd, relPath);
    if (fs.existsSync(absPath)) {
      Object.assign(merged, parseEnvFile(absPath));
      loadedFiles.push(relPath);
    }
  }

  return {
    mode: normalized,
    loadedFiles,
    env: merged
  };
}

export function extractProjectRef(url) {
  if (!url || typeof url !== 'string') return '';
  const match = url.match(/^https?:\/\/([a-z0-9-]+)\.supabase\.co/i);
  return match ? match[1] : '';
}

export function isPlaceholderValue(val) {
  if (!val || typeof val !== 'string') return true;
  const lower = val.toLowerCase();
  return (
    lower.includes('your-project-ref') ||
    lower.includes('your-staging-project-ref') ||
    lower.includes('your-publishable') ||
    lower.includes('your-staging-publishable') ||
    lower.includes('your-staging-service-role') ||
    lower.includes('your-service-role')
  );
}
