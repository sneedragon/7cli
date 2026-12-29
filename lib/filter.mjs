import { closeSync, mkdirSync, openSync, readFileSync, realpathSync, renameSync, unlinkSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { homedir } from 'node:os';
import { NAME_FORMATS, TIME_FORMATS } from './format.mjs';

export const MODES = ['hide', 'soft', 'milady', 'coal', 'bible'];

const VERSES = [
  ['Proverbs 17:28', 'Even a fool who keeps silent is considered wise.'],
  ['Ecclesiastes 3:7', 'A time to keep silence, and a time to speak.'],
  ['Proverbs 10:19', 'When words are many, transgression is not lacking.'],
  ['Proverbs 15:1', 'A soft answer turns away wrath, but a harsh word stirs up anger.'],
  ['Psalms 46:10', 'Be still, and know that I am God.'],
  ['James 1:19', 'Let every person be quick to hear, slow to speak, slow to anger.'],
  ['Proverbs 21:23', 'Whoever keeps his mouth and his tongue keeps himself out of trouble.'],
  ['Matthew 5:9', 'Blessed are the peacemakers, for they shall be called sons of God.'],
];

export function prefsPath(env = process.env) {
  if (env.SEVENCLI_PREFS) return env.SEVENCLI_PREFS;
  const base = env.XDG_CONFIG_HOME || join(homedir(), '.config');
  return join(base, '7cli', 'prefs.json');
}

function emptyPrefs() {
  return {
    mode: 'soft',
    paused: false,
    hideFiles: false,
    bell: true,
    notify: false,
    log: false,
    logPath: null,
    timeFormat: '24h',
    nameFormat: 'handle',
    lastUpdateCheck: 0,
    muted: Object.create(null), // handle -> { mode?: string, files?: boolean, filesOnly?: boolean }
    keywords: [],   // { word: string, whole: boolean }[]
    alerts: [],     // string[]
    avoided: { total: 0, stamps: [] }, // timestamps of last 7d + all-time total
  };
}

export function loadPrefs(file = prefsPath()) {
  try {
    const raw = JSON.parse(readFileSync(file, 'utf8'));
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw new Error('Invalid preferences.');
    const p = emptyPrefs();
    importFilters(p, { muted: {}, ...raw });
    p.paused = !!raw.paused;
    p.bell = raw.bell !== false;
    p.notify = !!raw.notify;
    p.log = !!raw.log;
    p.logPath = typeof raw.logPath === 'string' && raw.logPath.trim() ? raw.logPath.trim() : null;
    p.timeFormat = TIME_FORMATS.includes(raw.timeFormat) ? raw.timeFormat : '24h';
    p.nameFormat = NAME_FORMATS.includes(raw.nameFormat) ? raw.nameFormat : 'handle';
    p.lastUpdateCheck = Number(raw.lastUpdateCheck) || 0;
    if (raw.avoided && typeof raw.avoided === 'object') {
      p.avoided.total = Math.max(0, Number(raw.avoided.total) || 0);
      const cut = Date.now() - 7 * 86400_000;
      p.avoided.stamps = Array.isArray(raw.avoided.stamps)
        ? raw.avoided.stamps.filter((t) => typeof t === 'number' && t >= cut).slice(-5000)
        : [];
    }
    return p;
  } catch (error) {
    if (error.code === 'ENOENT') return emptyPrefs();
    throw new Error(`Could not read preferences at ${file}. Preserved the original file.`);
  }
}

export function savePrefs(p, file = prefsPath()) {
  mkdirSync(dirname(file), { recursive: true, mode: 0o700 });
  try { file = realpathSync(file); }
  catch (error) { if (error.code !== 'ENOENT') throw error; }
  const temp = `${file}.${process.pid}.tmp`;
  const data = JSON.stringify(p, null, 2) + '\n';
  const fd = openSync(temp, 'wx', 0o600);
  try {
    try { writeFileSync(fd, data); } finally { closeSync(fd); }
    renameSync(temp, file);
  } catch (error) {
    unlinkSync(temp);
    throw error;
  }
}

const escRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

export function matchKeyword(text, keywords) {
  const hay = String(text || '').toLowerCase();
  if (!hay || !keywords.length) return null;
  for (const k of keywords) {
    if (!k.word) continue;
    if (k.whole) {
      if (new RegExp(`(^|\\W)${escRe(k.word)}(\\W|$)`, 'i').test(hay)) return k.word;
    } else if (hay.includes(k.word)) {
      return k.word;
    }
  }
  return null;
}

export function evaluate(prefs, { handle, text, id }) {
  const h = String(handle || '').toLowerCase();
  const user = prefs.muted[h] || null;
  const permHideFiles = !!(user && user.files);

  if (prefs.paused) {
    return { filtered: false, mode: null, hideFiles: permHideFiles, reason: null };
  }

  let reason = null;
  let mode = prefs.mode;
  if (user && !user.filesOnly) {
    reason = 'user';
    if (user.mode && MODES.includes(user.mode)) mode = user.mode;
  } else {
    const kw = matchKeyword(text, prefs.keywords);
    if (kw) reason = `keyword:${kw}`;
  }

  if (!reason) {
    return { filtered: false, mode: null, hideFiles: permHideFiles, reason: null };
  }

  const hideFiles = permHideFiles || prefs.hideFiles || mode === 'milady' || mode === 'coal' || mode === 'bible';
  let verse = null;
  if (mode === 'bible') {
    let hash = 0;
    const seed = String(id || text || h);
    for (let i = 0; i < seed.length; i++) hash = (hash * 31 + seed.charCodeAt(i)) >>> 0;
    verse = VERSES[hash % VERSES.length];
  }
  return { filtered: true, mode, hideFiles, reason, verse };
}

export function noteAvoided(prefs, now = Date.now()) {
  const cut = now - 7 * 86400_000;
  prefs.avoided.total = (prefs.avoided.total || 0) + 1;
  prefs.avoided.stamps = (prefs.avoided.stamps || []).filter((t) => t >= cut);
  prefs.avoided.stamps.push(now);
  if (prefs.avoided.stamps.length > 5000) prefs.avoided.stamps.shift();
}

export function avoidedStats(prefs, now = Date.now()) {
  const stamps = prefs.avoided?.stamps || [];
  const d1 = stamps.filter((t) => t >= now - 86400_000).length;
  const d7 = stamps.filter((t) => t >= now - 7 * 86400_000).length;
  return { day: d1, week: d7, total: prefs.avoided?.total || 0 };
}

export function exportFilters(prefs) {
  return {
    version: 1,
    mode: prefs.mode,
    hideFiles: prefs.hideFiles,
    muted: prefs.muted,
    keywords: prefs.keywords,
    alerts: prefs.alerts,
  };
}

function clean(value) {
  if (typeof value !== 'string' || /[\x00-\x1f\x7f-\x9f]/.test(value)) throw new Error('Invalid filter text.');
  return value.trim().toLowerCase();
}

export function importFilters(prefs, raw) {
  if (Array.isArray(raw)) raw = { users: raw };
  if (!raw || typeof raw !== 'object') throw new Error('Expected a filter object or handle list.');
  if (!['muted', 'handles', 'users', 'keywords', 'alerts'].some((key) => key in raw)) throw new Error('Unrecognized filter format.');
  if (raw.version != null && raw.version !== 1) throw new Error('Unsupported filter version.');
  if (raw.mode != null && !MODES.includes(raw.mode)) throw new Error('Unknown filter mode.');
  if ('hideFiles' in raw && typeof raw.hideFiles !== 'boolean') throw new Error('Invalid attachment setting.');
  for (const field of ['users', 'handles', 'keywords', 'alerts']) {
    if (field in raw && !Array.isArray(raw[field])) throw new Error(`Expected a list of ${field}.`);
  }

  // Stage the whole import so an invalid entry cannot leave a partial merge.
  const muted = Object.assign(Object.create(null), prefs.muted);
  const keywords = new Map(prefs.keywords.map((k) => [k.word, k]));
  const alerts = new Set(prefs.alerts);
  for (const item of [...(raw.users ?? []), ...(raw.handles ?? [])]) {
    const h = clean(item).replace(/^[@~]/, '');
    if (h && !muted[h]) muted[h] = {};
  }
  if ('muted' in raw) {
    if (!raw.muted || typeof raw.muted !== 'object' || Array.isArray(raw.muted)) throw new Error('Expected a mute map.');
    for (const [key, entry] of Object.entries(raw.muted)) {
      const h = clean(key).replace(/^[@~]/, '');
      if (!h) continue;
      if (!entry || typeof entry !== 'object' || Array.isArray(entry)) throw new Error('Invalid mute settings.');
      if (entry.mode != null && !MODES.includes(entry.mode)) throw new Error('Unknown mute mode.');
      for (const flag of ['files', 'filesOnly']) {
        if (flag in entry && typeof entry[flag] !== 'boolean') throw new Error('Invalid attachment setting.');
      }
      if (entry.filesOnly && (!entry.files || entry.mode)) throw new Error('Conflicting mute settings.');
      muted[h] = {
        ...(entry.mode ? { mode: entry.mode } : {}),
        ...(entry.files ? { files: true } : {}),
        ...(entry.files && entry.filesOnly ? { filesOnly: true } : {}),
      };
    }
  }
  for (const k of raw.keywords ?? []) {
    const word = clean(typeof k === 'string' ? k : k?.word);
    if (typeof k === 'object' && k !== null && 'whole' in k && typeof k.whole !== 'boolean') throw new Error('Invalid keyword setting.');
    if (word) keywords.set(word, { word, whole: !!(typeof k === 'object' && k && (k.whole || k.mode === 'whole')) });
  }
  for (const item of raw.alerts ?? []) {
    const word = clean(item);
    if (word) alerts.add(word);
  }
  const added = {
    users: Object.keys(muted).length - Object.keys(prefs.muted).length,
    keywords: keywords.size - prefs.keywords.length,
  };
  Object.assign(prefs, {
    muted,
    keywords: [...keywords.values()],
    alerts: [...alerts],
    mode: raw.mode ?? prefs.mode,
    hideFiles: raw.hideFiles ?? prefs.hideFiles,
  });
  return added;
}
