#!/usr/bin/env node
import { createInterface } from 'node:readline';
import { homedir } from 'node:os';
import { readFileSync, writeFileSync } from 'node:fs';
import { spawn } from 'node:child_process';
import { RChat, EMOJI } from '../lib/rchat.mjs';
import { HubClient, joinURL } from '../lib/hub.mjs';
import { clearSession, loadSession, saveSession, sessionPath } from '../lib/session.mjs';
import { browserCommand, firstUrlIn, mediaOf, osc8, renderImage, shortMediaLabel } from '../lib/media.mjs';
import { MODES, avoidedStats, evaluate, exportFilters, importFilters, loadPrefs, noteAvoided, prefsPath, savePrefs } from '../lib/filter.mjs';
import { appendLog, checkUpdate, defaultLogPath, sendNotify } from '../lib/extras.mjs';
import { DEFAULT_CLIENT_ID, DiscordBridge } from '../lib/discord-rpc.mjs';
import { formatAuthorLabel, formatTimestamp, NAME_FORMATS, TIME_FORMATS } from '../lib/format.mjs';
import { buildThread } from '../lib/thread.mjs';
import { createDemoEnv } from '../lib/demo.mjs';

const VERSION = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).version;

const HUB_URL = process.env.HUB_URL || 'https://sevensevenseven.net';
const API_URL = process.env.REMILIA_API || 'https://www.remilia.net/api/v1';
const SITE_URL = (() => { try { return new URL(API_URL).origin; } catch { return 'https://www.remilia.net'; } })();
const NO_COLOR = !!process.env.NO_COLOR || !process.stdout.isTTY;

const ansi = (code, text) => (NO_COLOR ? text : `\x1b[${code}m${text}\x1b[0m`);
const dim = (t) => ansi('2', t);
const bold = (t) => ansi('1', t);
const cyan = (t) => ansi('36', t);
const green = (t) => ansi('32', t);
const yellow = (t) => ansi('33', t);
const red = (t) => ansi('31', t);
const NAME_PALETTE = ['36', '35', '33', '34', '96', '95'];

function safeHttpUrl(u) {
  if (typeof u !== 'string') return null;
  try {
    const parsed = new URL(u);
    return parsed.protocol === 'https:' || parsed.protocol === 'http:' ? parsed.href : null;
  } catch { return null; }
}

function nameColor(handle, isMe) {
  const styled = isMe ? bold(green(`~${handle}`)) : (() => {
    let h = 0;
    for (let i = 0; i < handle.length; i++) h = (h * 31 + handle.charCodeAt(i)) >>> 0;
    return bold(ansi(NAME_PALETTE[h % NAME_PALETTE.length], `~${handle}`));
  })();
  return osc8(`${HUB_URL.replace(/\/$/, '')}/u/${encodeURIComponent(handle)}`, styled, NO_COLOR);
}

function sanitize(s) {
  return String(s ?? '')
    .replace(/\r\n?/g, '\n')
    .replace(/\x1b\[[0-?]*[ -/]*[@-~]/g, '')
    .replace(/\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)/g, '')
    .replace(/\x1b[@-Z\\-_]/g, '')
    .replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]/g, '');
}

function hexBadge(tag, hex, url) {
  const cleanTag = sanitize(tag).replace(/[^A-Za-z0-9_-]/g, '').slice(0, 8);
  const label = `[${cleanTag}]`;
  const styled = (NO_COLOR || !hex || !/^#[0-9a-fA-F]{6}$/.test(hex))
    ? bold(label)
    : `\x1b[1;38;2;${parseInt(hex.slice(1, 3), 16)};${parseInt(hex.slice(3, 5), 16)};${parseInt(hex.slice(5, 7), 16)}m${label}\x1b[0m`;
  const safe = safeHttpUrl(url);
  return safe ? osc8(safe, styled, NO_COLOR) : styled;
}

function gameLinks(game) {
  const badge = hexBadge(game.tag, game.colour, game.url);
  const link = joinURL(game);
  if (!link) return badge;
  return badge + ' ' + (NO_COLOR ? 'Join ' + link : osc8(link, cyan('Join')));
}

function richMeta(game) {
  const bits = [];
  if (game.doing) bits.push(sanitize(game.doing).replace(/\s+/g, ' ').trim());
  if (Array.isArray(game.party) && game.party.length === 2) bits.push(`(${game.party[0]}/${game.party[1]})`);
  if (typeof game.since === 'number') {
    const m = Math.floor((Date.now() - game.since) / 60_000);
    if (m >= 1) bits.push(m < 60 ? `${m}m` : `${Math.floor(m / 60)}h`);
  }
  return bits.length ? dim(` · ${bits.join(' ')}`) : '';
}

function wrapText(text, firstWidth, width) {
  const out = [];
  for (const rawLine of text.split(/\r?\n/)) {
    if (!rawLine) { out.push(''); continue; }
    let line = rawLine;
    while (line.length > (out.length ? width : firstWidth)) {
      const available = out.length ? width : firstWidth;
      let cut = line.lastIndexOf(' ', available);
      if (cut < Math.max(1, Math.floor(available * 0.4))) cut = available;
      if (/[\uD800-\uDBFF]/.test(line[cut - 1])) cut++;
      out.push(line.slice(0, cut).trimEnd());
      line = line.slice(cut).trimStart();
    }
    out.push(line);
  }
  return out;
}

function openBrowser(url) {
  try {
    const [executable, args] = browserCommand(url);
    const child = spawn(executable, args, { detached: true, stdio: 'ignore' });
    child.on('error', () => {});
    child.unref();
  } catch {}
}

function msOf(ts) {
  if (typeof ts === 'number') return ts < 1e12 ? ts * 1000 : ts;
  const t = Date.parse(ts);
  return Number.isNaN(t) ? 0 : t;
}

function fmtTime(ts) {
  const d = new Date(msOf(ts));
  if (Number.isNaN(d.getTime())) return '??:??';
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
}

function authorOf(m) {
  const a = m.author || {};
  const handle = sanitize(a.handle || a.username || 'unknown').replace(/[^A-Za-z0-9_.-]/g, '').toLowerCase() || 'unknown';
  const name = sanitize(a.display_name || a.displayName || a.name || handle).replace(/\s+/g, ' ').trim() || handle;
  return { handle, name };
}

async function loginFlow(hub, file) {
  const start = await hub.startLogin();
  if (!start.ok || !start.data?.code) {
    console.error(red(`Could not start sign-in at ${HUB_URL} (${start.status || 'no connection'}).`));
    process.exit(1);
  }
  const { code, secret } = start.data;
  const login = new URL('/cli/auth', HUB_URL);
  login.searchParams.set('code', code);
  const url = login.href;
  console.log('');
  console.log(bold('Sign in to 7CLI'));
  console.log(`Code: ${bold(green(sanitize(code)))}`);
  console.log(`Open: ${cyan(url)}`);
  console.log(dim('Waiting for browser confirmation...'));
  openBrowser(url);

  const deadline = Date.now() + (start.data.expiresIn || 300) * 1000;
  while (Date.now() < deadline) {
    await new Promise((r) => setTimeout(r, 2000));
    const p = await hub.pollLogin(code, secret);
    if (p.status === 404 || p.data?.status === 'expired') {
      console.error(red('Sign-in code expired. Run 7cli again.'));
      process.exit(1);
    }
    if (p.ok && p.data?.status === 'ok' && p.data.cliToken) {
      const sess = { cliToken: p.data.cliToken, handle: p.data.handle, name: p.data.name };
      saveSession(sess, file);
      return sess;
    }
  }
  console.error(red('Sign-in timed out. Run 7cli again.'));
  process.exit(1);
}

async function main() {
  const args = process.argv.slice(2);
  const file = sessionPath();
  const hub = new HubClient({ url: HUB_URL });

  if (args.includes('-h') || args.includes('--help')) {
    console.log([
      `7cli v${VERSION} — terminal client for remilia.net global chat (777.network)`,
      '',
      'Usage: 7cli [--demo] [--images] [--notify] [--log] [--rpc] [--rpc-id <id>] [--no-presence] [--update] [--logout] [--help]',
      '',
      'Options:',
      '  --demo            Run offline against a synthetic local chat (no login, no disk writes)',
      '  --images          Auto-preview incoming images inline in the terminal',
      '  --notify          Desktop notifications on mentions, replies, and alert words',
      '  --log             Append chat lines to ~/.local/share/7cli/chat.log',
      '  --rpc             Mirror your live 777.network game status to local Discord',
      '  --rpc-id <id>     Discord Application ID (or set DISCORD_CLIENT_ID)',
      '  --no-presence     Hide your 7CLI tag and do not report live presence',
      '  --update          Check GitHub for a newer release and exit',
      '  --logout          Sign out and remove saved session',
      '',
      'Environment:',
      '  HUB_URL               Hub origin (default: https://sevensevenseven.net)',
      '  REMILIA_API           Chat API base (default: https://www.remilia.net/api/v1)',
      '  REMILIA_ACCESS_TOKEN  Use a RemiliaNET API v1 Bearer token directly (skips hub login)',
      '  SEVENCLI_SESSION      Path to session file',
      '  SEVENCLI_PREFS        Path to prefs/filters file',
      '  SEVENCLI_LOG          Path to chat log file',
      '  SEVENCLI_NO_PRESENCE  Set to 1 to disable presence by default',
      '  SEVENCLI_IMAGES       Set to 1 to auto-preview images by default',
      '  SEVENCLI_RPC          Set to 1 to enable Discord Rich Presence by default',
      '  DISCORD_CLIENT_ID     Override the Discord Application ID for --rpc',
      '  NO_COLOR              Disable ANSI colors',
    ].join('\n'));
    return;
  }

  if (args.includes('--update')) {
    const r = await checkUpdate(VERSION);
    if (!r.ok) { console.error(red('Could not check for updates.')); process.exit(1); }
    if (r.newer) console.log(`${green(`Update available: ${r.tag}`)} (current v${VERSION})\nRun: npm i -g github:sneedragon/7cli\n${r.url}`);
    else console.log(`Up to date (v${VERSION}, latest ${r.tag}).`);
    return;
  }

  const demoMode = args.includes('--demo');
  const envToken = !demoMode ? String(process.env.REMILIA_ACCESS_TOKEN || '').trim() : '';
  const demo = demoMode ? createDemoEnv() : null;
  const fetcher = demo ? demo.fetch : globalThis.fetch;
  const activeHub = demo ? new HubClient({ url: HUB_URL, fetch: fetcher }) : hub;

  let presenceOn = !demoMode && !envToken && !args.includes('--no-presence') && !args.includes('--silent') && process.env.SEVENCLI_NO_PRESENCE !== '1';
  let autoImages = args.includes('--images') || process.env.SEVENCLI_IMAGES === '1';
  const rpcIdIdx = args.indexOf('--rpc-id');
  const rpcClientId = (rpcIdIdx >= 0 && args[rpcIdIdx + 1]) || process.env.DISCORD_CLIENT_ID || DEFAULT_CLIENT_ID;
  let rpcOn = !demoMode && (args.includes('--rpc') || process.env.SEVENCLI_RPC === '1');

  if (args.includes('--logout')) {
    const s = loadSession(file);
    if (s) await hub.logout(s.cliToken);
    clearSession(file);
    console.log('Signed out.');
    return;
  }

  let session;
  if (demo) {
    session = demo.session;
  } else if (envToken) {
    const meRes = await fetcher(`${API_URL.replace(/\/$/, '')}/me`, {
      headers: { Accept: 'application/json', Authorization: `Bearer ${envToken}`, 'User-Agent': '7cli/0.1' },
      signal: AbortSignal.timeout(10_000),
    }).catch(() => null);
    if (!meRes || !meRes.ok) {
      console.error(red(`REMILIA_ACCESS_TOKEN rejected (${meRes ? meRes.status : 'no connection'}).`));
      process.exit(1);
    }
    const meData = await meRes.json().catch(() => ({}));
    const h = String(meData?.user?.username || meData?.handle || 'me').toLowerCase();
    const n = String(meData?.user?.displayName || meData?.display_name || h);
    session = { cliToken: '', handle: h, name: n };
  } else {
    session = loadSession(file);
    if (!session) session = await loginFlow(activeHub, file);
  }

  let cachedToken = envToken || null;
  let tokenUntil = envToken ? Number.MAX_SAFE_INTEGER : 0;

  let renewing;
  async function getAccessToken(fresh, previous) {
    if (envToken) return envToken;
    if (renewing) return renewing;
    if (cachedToken && (!fresh || previous !== cachedToken) && tokenUntil - Date.now() > 60_000) return cachedToken;
    cachedToken = null;
    renewing = renewToken().finally(() => { renewing = null; });
    return renewing;
  }

  async function renewToken() {
    if (envToken) return envToken;
    const r = await activeHub.getToken(session.cliToken, { silent: !presenceOn });
    if (r.status === 401) {
      if (!demoMode && loadSession(file)?.cliToken === session.cliToken) clearSession(file);
      return null;
    }
    if (!r.ok || !r.data?.token) throw new Error('Could not get a chat token. Try again later.');
    cachedToken = r.data.token;
    tokenUntil = r.data.until || Date.now() + 240_000;
    if (!demoMode && r.data.cliToken && r.data.cliToken !== session.cliToken) {
      session = { ...session, cliToken: r.data.cliToken };
      saveSession(session, file);
    }
    return cachedToken;
  }

  const initial = await getAccessToken(true);
  if (!initial) {
    console.log(yellow('Saved sign-in expired. Signing in again...'));
    session = await loginFlow(activeHub, file);
    if (!(await getAccessToken(true))) {
      console.error(red('Could not get a chat token. Try again later.'));
      process.exit(1);
    }
  }

  const prefFile = prefsPath();
  const prefs = demoMode
    ? { mode: 'soft', paused: false, hideFiles: false, bell: false, notify: false, log: false, logPath: null, timeFormat: '24h', nameFormat: 'handle', lastUpdateCheck: Date.now(), muted: Object.create(null), keywords: [], alerts: [], avoided: { total: 0, stamps: [] } }
    : loadPrefs(prefFile);
  const persistPrefs = () => { if (!demoMode) savePrefs(prefs, prefFile); };
  let notify = args.includes('--notify') || prefs.notify;
  let logging = args.includes('--log') || prefs.log;
  const filterPath = path => path.trim().replace(/^~\//, () => homedir() + '/');

  const ALL_CMDS = [
    '/help', '/reply', '/thread', '/react', '/jump', '/view', '/open', '/images', '/older', '/who',
    '/time', '/names',
    '/find', '/u', '/poke', '/friend', '/accept', '/trophy', '/beetle',
    '/claim', '/hunt', '/ubc', '/cheese', '/junk', '/faucet', '/cd', '/cooldowns',
    '/mute', '/unmute', '/muted', '/block', '/unblock', '/peek', '/filter', '/pause',
    '/mute-files', '/export', '/import', '/alert', '/bell', '/notify', '/log',
    '/presence', '/status', '/rpc', '/roll', '/flip', '/shrug', '/logout', '/quit',
  ];

  const numById = new Map();
  const idByNum = new Map();
  let seq = 0;
  const tagsByHandle = new Map();
  const statusByHandle = new Map();
  const seenHandles = new Set([session.handle]);
  const askedHandles = new Set();
  const IDLE_MS = 10 * 60_000;
  let myStatus = 'online';
  let lastActivityAt = Date.now();
  let wasIdle = false;
  let lastSpeaker = null;
  let lastSpeakerAt = 0;

  function completer(line) {
    if (line.startsWith('/')) {
      const m = /^(\S+)\s+(.*)$/.exec(line);
      if (!m) {
        const hits = ALL_CMDS.filter((c) => c.startsWith(line));
        return [hits.length ? hits : ALL_CMDS, line];
      }
      const word = m[2];
      if (m[1] === '/status') {
        const clean = word.toLowerCase();
        const opts = ['online', 'away', 'busy', 'invisible'].filter((s) => s.startsWith(clean));
        return [opts, word];
      }
      if (word.startsWith('~') || /^\/(?:mute|unmute|mute-files|u|poke|friend|accept|trophy|beetle)$/.test(m[1])) {
        const clean = word.replace(/^~/, '').toLowerCase();
        const prefix = word.startsWith('~') ? '~' : '';
        const hits = [...seenHandles].filter((h) => h.startsWith(clean)).map((h) => prefix + h);
        return [hits, word];
      }
      return [[], line];
    }
    const at = /(?:^|\s)(~[a-z0-9_.-]*)$/i.exec(line);
    if (at) {
      const clean = at[1].slice(1).toLowerCase();
      const hits = [...seenHandles].filter((h) => h.startsWith(clean)).map((h) => '~' + h);
      return [hits, at[1]];
    }
    return [[], line];
  }

  const rl = createInterface({ input: process.stdin, output: process.stdout, prompt: process.stdout.isTTY ? `${green(`~${session.handle}`)}> ` : '', completer });

  function writeLine(text) {
    if (process.stdout.isTTY) {
      const { rows } = rl.getCursorPos();
      process.stdout.write('\r' + (rows ? `\x1b[${rows}A` : '') + '\x1b[0J');
      rl.prevRows = 0;
      console.log(text);
      rl.prompt(true);
    } else {
      console.log(text);
    }
  }

  function numberOf(id) {
    let n = numById.get(id);
    if (!n) {
      n = ++seq;
      numById.set(id, n);
      idByNum.set(n, id);
    }
    return n;
  }

  const CONT_PREFIX = '      ';
  const wrapWidth = () => Math.max(4, (process.stdout.columns || 80) - CONT_PREFIX.length);

  function isForMe(m, handle) {
    if (handle === session.handle) return false;
    const text = String(m.text || '').toLowerCase();
    const meRe = new RegExp(`(^|\\s)[~@]${session.handle.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`, 'i');
    if (meRe.test(text)) return true;
    if (m.reply_to_id) {
      const parent = chat.get(String(m.reply_to_id));
      if (parent && authorOf(parent).handle === session.handle) return true;
    }
    for (const w of prefs.alerts) if (w && text.includes(w)) return true;
    return false;
  }

  function filterFor(m) {
    return evaluate(prefs, { handle: authorOf(m).handle, text: m.text, id: m.id });
  }

  function visible(m) {
    const f = filterFor(m);
    return !f.filtered || f.mode !== 'hide';
  }

  function formatBlock(m, { forceHeader = false, bypassFilter = false } = {}) {
    const n = numberOf(m.id);
    const { handle } = authorOf(m);
    seenHandles.add(handle);
    const ts = msOf(m.created_at);
    const f = bypassFilter ? { filtered: false, mode: null, hideFiles: false } : filterFor(m);
    if (f.filtered && f.mode === 'hide') {
      return { text: null, media: [], n, filtered: true, ping: false };
    }

    const sameGroup = !forceHeader && !f.filtered && lastSpeaker === handle && ts - lastSpeakerAt >= 0 && ts - lastSpeakerAt < 5 * 60_000;
    lastSpeaker = forceHeader || (f.filtered && f.mode === 'bible') ? null : handle;
    lastSpeakerAt = ts;

    const ping = !f.filtered && isForMe(m, handle);
    const TAG_SLOT = 7; // fits up to 5-char tag + brackets, e.g. [Layer]
    const tsLabel = formatTimestamp(ts, prefs.timeFormat);
    const head = `${ping ? yellow(tsLabel) : dim(tsLabel)} ${dim(`#${n}`.padEnd(4))}`;
    let speaker = '';
    if (f.filtered && f.mode === 'bible') {
      speaker = ` ${' '.repeat(TAG_SLOT)} ${dim('✝')} ${dim(f.verse[0])}:`;
    } else if (!sameGroup) {
      const tags = (tagsByHandle.get(handle) || []).filter((p) => p.tag);
      const isBusy = statusByHandle.get(handle) === 'busy';
      const first = tags[0] || null;
      const rest = tags.slice(1);
      const firstLen = first ? sanitize(first.tag).replace(/[^A-Za-z0-9_-]/g, '').slice(0, 8).length + 2 : 0;
      const badge = first
        ? hexBadge(first.tag, first.colour, isBusy ? null : (joinURL(first) || first.url)) + ' '.repeat(Math.max(0, TAG_SLOT - firstLen))
        : ' '.repeat(TAG_SLOT);
      const extra = rest.length ? ' ' + rest.map((p) => hexBadge(p.tag, p.colour, isBusy ? null : (joinURL(p) || p.url))).join(' ') : '';
      const displayLabel = formatAuthorLabel(authorOf(m), prefs.nameFormat);
      const styledLabel = f.filtered && f.mode === 'soft'
        ? dim(displayLabel)
        : prefs.nameFormat === 'handle'
          ? nameColor(handle, handle === session.handle)
          : osc8(`${HUB_URL.replace(/\/$/, '')}/u/${encodeURIComponent(handle)}`, handle === session.handle ? bold(green(displayLabel)) : bold(cyan(displayLabel)), NO_COLOR);
      speaker = ` ${badge} ${styledLabel}${extra}:`;
    } else {
      speaker = ` ${' '.repeat(TAG_SLOT)}`;
    }
    const firstPrefix = `${head}${speaker} `;

    let cleanBody = sanitize(m.text || '').trim();
    let media = f.hideFiles ? [] : mediaOf(m, SITE_URL);
    if (f.filtered) {
      if (f.mode === 'milady') cleanBody = 'milady';
      else if (f.mode === 'coal') cleanBody = '[coal filtered]';
      else if (f.mode === 'bible') cleanBody = f.verse[1];
    }

    const editedMs = m.edited_at ? msOf(m.edited_at) : 0;
    const edited = editedMs && ts && editedMs - ts > 120_000 && !f.filtered ? dim(' (edited)') : '';
    const reacts = !f.filtered && (m.reactions || []).length
      ? ' ' + m.reactions.map((r) => `${r.emoji}${r.count}`).join(' ')
      : '';

    let replyTag = '';
    if (m.reply_to_id && !(f.filtered && f.mode === 'bible')) {
      const parent = chat.get(String(m.reply_to_id));
      if (parent && visible(parent)) {
        const ph = authorOf(parent).handle;
        replyTag = dim('↩ ') + osc8(`${HUB_URL.replace(/\/$/, '')}/u/${encodeURIComponent(ph)}`, dim(`~${ph}`), NO_COLOR) + dim(': ');
      } else {
        replyTag = dim('↩ ');
      }
    }

    const out = [];
    const paint = (s) => (f.filtered ? dim(s) : s);
    if (cleanBody) {
      const firstWidth = (process.stdout.columns || 80) - sanitize(firstPrefix + replyTag).length;
      const wrapped = wrapText(cleanBody, Math.max(0, firstWidth), wrapWidth());
      for (let i = 0; i < wrapped.length; i++) {
        const isLast = i === wrapped.length - 1;
        const suffix = isLast ? (f.filtered ? dim(' (/peek)') : edited + (media.length ? '' : reacts)) : '';
        out.push(`${i === 0 ? firstPrefix + replyTag : CONT_PREFIX}${paint(wrapped[i])}${suffix}`);
      }
    }

    for (let i = 0; i < media.length; i++) {
      const item = media[i];
      const tag = item.kind === 'video' ? yellow('[vid]') : cyan('[img]');
      const link = osc8(item.url, dim(shortMediaLabel(item.url)), NO_COLOR);
      const hint = i === 0 ? dim(' (/view)') : '';
      const prefix = !cleanBody && i === 0 ? firstPrefix + replyTag : CONT_PREFIX;
      const tail = i === media.length - 1 ? reacts : '';
      out.push(`${prefix}${tag} ${link}${hint}${tail}`);
    }

    if (!cleanBody && !media.length) {
      const emptyLabel = f.hideFiles && mediaOf(m, SITE_URL).length ? dim('[attachment hidden] (/peek)') : dim('(empty)');
      out.push(`${firstPrefix}${replyTag}${emptyLabel}${edited}${reacts}`);
    }

    return { text: out.join('\n'), media, n, filtered: f.filtered, ping };
  }

  async function previewMessageImages(m, n) {
    const media = mediaOf(m, SITE_URL);
    if (!media.length) return false;
    const img = media.find((x) => x.kind === 'image') || media[0];
    const r = await renderImage(img.thumb || img.url, { apiBase: API_URL, cols: Math.min(44, wrapWidth()), noColor: NO_COLOR });
    const current = filterFor(m);
    if (chat.get(m.id) !== m || current.filtered || current.hideFiles) return false;
    if (r.ok) writeLine(r.output);
    else writeLine(`${CONT_PREFIX}${dim(`preview #${n}: ${r.error}`)}`);
    return true;
  }

  async function refreshTags(onlyHandles) {
    const handles = (onlyHandles && onlyHandles.length ? onlyHandles : [...seenHandles]).slice(-100);
    if (!handles.length) return;
    for (const h of handles) askedHandles.add(h);
    const r = await activeHub.where(handles);
    if (!r.ok || !r.data?.where) return;
    for (const h of handles) {
      const list = r.data.where[h];
      if (Array.isArray(list) && list.length) tagsByHandle.set(h, list.filter(tag => tag?.tag));
      else tagsByHandle.delete(h);
      const st = r.data.status?.[h];
      if (st === 'online' || st === 'away' || st === 'busy') statusByHandle.set(h, st);
      else statusByHandle.delete(h);
    }
    return handles;
  }

  const chat = RChat.create({
    api: API_URL,
    userAgent: '7cli/0.1',
    token: getAccessToken,
    fetch: fetcher,
  });

  let lastStatus = '';
  function showStatus(s) {
    if (s === lastStatus) return;
    lastStatus = s;
    if (s === 'signin') writeLine(yellow('Session expired. Restart 7cli to sign in again.'));
    else if (s) writeLine(yellow(s));
  }
  chat.on('signin', () => showStatus('signin'));
  chat.on('status', showStatus);

  let output = Promise.resolve();
  let previews = Promise.resolve();
  chat.on('add', (lines, older, initial) => {
    output = output.then(() => printMessages(lines, older, initial))
      .catch(() => writeLine(yellow('  Could not display or save a chat update.')));
  });

  async function printMessages(lines, older, initial) {
    const unknown = [];
    for (const m of lines) {
      const h = authorOf(m).handle;
      seenHandles.add(h);
      if (!askedHandles.has(h)) unknown.push(h);
    }
    if (initial) unknown.push(session.handle);
    if (unknown.length) {
      // Show fast badges inline. A slow tag lookup must not hold up the conversation.
      await Promise.race([refreshTags([...new Set(unknown)]), new Promise(resolve => setTimeout(resolve, 250))]);
    }
    if (older) {
      lastSpeaker = null;
      writeLine(dim('  ─── older messages ───'));
    }
    let avoidedDirty = false;
    for (const line of lines) {
      const m = chat.get(line.id);
      if (!m) continue;
      const block = formatBlock(m);
      if (block.filtered) { noteAvoided(prefs); avoidedDirty = true; }
      if (block.text !== null) writeLine(block.text);
      if (logging && !initial && !older && !block.filtered) {
        const { handle } = authorOf(m);
        const body = sanitize(m.text || '').replace(/\s+/g, ' ').trim();
        const med = block.media.map((x) => `[${x.kind} ${x.url}]`).join(' ');
        appendLog(prefs.logPath || defaultLogPath(), `${new Date(msOf(m.created_at)).toISOString()} ~${handle}: ${[body, med].filter(Boolean).join(' ')}`);
      }
      if (block.ping && !initial && !older && myStatus !== 'busy') {
        if (prefs.bell && process.stdout.isTTY) process.stdout.write('\x07');
        if (notify) sendNotify(`7CLI · ~${authorOf(m).handle}`, sanitize(m.text || '[media]'));
      }
      if (autoImages && !initial && !older && block.media.length && !block.filtered) {
        previews = previews.then(() => {
          const f = filterFor(m);
          if (autoImages && chat.get(m.id) === m && !f.filtered && !f.hideFiles) return previewMessageImages(m, block.n);
        }).catch(() => writeLine(dim('  Preview unavailable.')));
      }
    }
    if (avoidedDirty) persistPrefs();
    if (older) {
      lastSpeaker = null;
      writeLine(dim('  ─── end older ───'));
    }
  }

  chat.on('change', (m) => {
    const n = numById.get(m.id);
    if (!n) return;
    const block = formatBlock(m, { forceHeader: true });
    if (block.text !== null) writeLine(dim(`  [updated #${n}]`) + '\n' + block.text);
  });

  chat.on('drop', (id) => {
    idByNum.delete(numById.get(id));
    numById.delete(id);
  });

  chat.on('remove', (id) => {
    const n = numById.get(id);
    if (n) {
      writeLine(dim(`  [deleted #${n}]`));
      idByNum.delete(n);
      numById.delete(id);
    }
  });

  console.log('');
  console.log(`  ${bold('7CLI')} ${demoMode ? yellow('[DEMO]') : presenceOn ? hexBadge('7CLI', '#3f9c4b', `${HUB_URL.replace(/\/$/, '')}/p/7cli`) : dim('[presence off]')}  ${dim(`v${VERSION} · remilia.net global chat`)}`);
  console.log(`  ${dim(demoMode ? 'Offline demo mode (no login, no network, no disk writes) · /help for commands · /quit to leave' : `Signed in as ~${session.handle} · /help for commands · /quit to leave`)}`);
  console.log('');

  if (!demoMode && Date.now() - prefs.lastUpdateCheck > 24 * 3600_000) {
    prefs.lastUpdateCheck = Date.now();
    persistPrefs();
    void checkUpdate(VERSION).then((r) => {
      if (r.ok && r.newer) writeLine(dim(`  Update available: ${r.tag} — run "npm i -g github:sneedragon/7cli"`));
    });
  }

  chat.start();
  rl.prompt();

  const pingTimer = setInterval(() => {
    if (!presenceOn) return;
    const idle = Date.now() - lastActivityAt >= IDLE_MS;
    wasIdle = idle;
    void activeHub.ping(session.cliToken, { idle }).then((r) => {
      if (r?.ok && r.data?.effective) myStatus = r.data.effective;
    });
  }, 60_000);
  const tagTimer = setInterval(() => { void refreshTags(); }, 45_000);
  const rpc = new DiscordBridge({
    handle: session.handle,
    clientId: rpcClientId,
    hubUrl: HUB_URL,
    log: (m) => writeLine(dim(`  [rpc] ${m}`)),
  });
  if (rpcOn) rpcOn = rpc.start();

  let exiting = false;
  const markActive = () => {
    lastActivityAt = Date.now();
    if (wasIdle && presenceOn && !exiting) {
      wasIdle = false;
      void activeHub.ping(session.cliToken, { idle: false }).then((r) => {
        if (r?.ok && r.data?.effective) myStatus = r.data.effective;
      });
    }
  };
  process.stdin.on('data', markActive);
  async function shutdown(code = 0) {
    if (exiting) return;
    exiting = true;
    clearInterval(pingTimer);
    clearInterval(tagTimer);
    rpc.stop();
    chat.stop();
    rl.close();
    if (presenceOn) await activeHub.leave(session.cliToken).catch(() => {});
    process.exit(code);
  }

  process.on('SIGINT', () => { console.log(''); void shutdown(0); });
  process.on('SIGTERM', () => { void shutdown(0); });
  rl.on('close', () => { void shutdown(0); });

  function resolveTarget(spec, pred = visible) {
    // A batch waiting for tags has not been displayed or numbered yet.
    const all = chat.all().filter(m => numById.has(m.id));
    if (!spec) {
      for (let i = all.length - 1; i >= 0; i--) if (pred(all[i])) return all[i];
      return null;
    }
    const clean = spec.trim();
    if (/^#?\d+$/.test(clean)) {
      const id = idByNum.get(parseInt(clean.replace(/^#/, ''), 10));
      const message = id && chat.get(id);
      return message && pred(message) ? message : null;
    }
    const h = clean.replace(/^[@~]/, '').toLowerCase();
    for (let i = all.length - 1; i >= 0; i--) {
      if (authorOf(all[i]).handle === h && pred(all[i])) return all[i];
    }
    return null;
  }

  rl.on('line', async (raw) => {
    markActive();
    const text = raw.trim();
    if (!text) { rl.prompt(); return; }

    if (text === '/quit' || text === '/q' || text === '/exit') {
      await shutdown(0);
      return;
    }
    if (text === '/help' || text === '/h') {
      writeLine([
        '',
        bold('  Chat:'),
        '  /r [~user] <text>      Reply to latest message or ~user (alias: /reply)',
        '  /thread [~user|#n]     Show full reply chain (alias: /t)',
        '  /j [~user]             Show original message of latest reply (alias: /jump)',
        '  /time [24h|sec|12h|rel]  Set timestamp format',
        '  /names [handle|name|both] Set author label style',
        `  /react [~user] <1-5>   Toggle reaction (${EMOJI.map((e, i) => `${i + 1}=${e}`).join(' ')})`,
        '  /view [~user] | /open  Preview latest image inline or open in browser',
        '  /images [on|off]       Toggle auto-previewing incoming images',
        '  /find <text>           Search loaded messages',
        '  /u <handle>            Show profile and game Join links',
        '  /poke <handle>         Poke someone on remilia.net',
        '  /friend | /accept <u>  Send or accept a friend request',
        '  /trophy [handle]       View BeetleGame trophy shelf (alias: /beetle)',
        '  /claim | /hunt         Claim Beetle | Beetle Hunt',
        '  /ubc | /junk | /cd     Claim UBC cheese | Junk Faucet | show cooldowns',
        '  /older | /who          Load older messages | show tags and Join links',
        '  /roll [max] | /flip | /shrug [text]',
        '  //text                 Send a literal /text',
        '',
        bold('  Filters & Alerts:'),
        '  /mute <user|#n> [mode] Mute user (modes: hide|soft|milady|coal|bible)',
        '  /unmute <user>         Unmute user and clear overrides',
        '  /block [-w] <word>     Block keyword (-w for whole word)',
        '  /unblock <word>        Remove blocked keyword',
        '  /peek <n>              Show original unfiltered message #n',
        '  /muted                 List muted users, keywords, and coal avoided stats',
        '  /filter mode <mode>    Set default filter mode (hide|soft|milady|coal|bible)',
        '  /filter files [on|off] Hide attachments for muted users',
        '  /mute-files <user>     Permanently hide attachments for one user',
        '  /pause                 Pause or resume filtering',
        '  /export [--force] [file] | /import <file>',
        '  /alert add|del|list    Highlight & ping on alert words',
        '  /bell | /notify        Toggle terminal bell | desktop notifications',
        '  /log [on|off|path]     Log chat to a local file',
        '',
        bold('  Session:'),
        '  /presence [on|off]     Toggle live 7CLI tag and user count',
        '  /status [online|away|busy|invisible] Set availability status',
        '  /rpc [on|off]          Toggle local Discord Rich Presence',
        '  /logout | /quit        Sign out | leave chat and clear 7CLI tag',
        '',
      ].join('\n'));
      return;
    }
    if (text === '/older') {
      const n = await chat.older();
      if (n === 0) writeLine(dim('  No older messages.'));
      return;
    }
    const timeCmd = /^\/time(?:\s+(\S+))?$/i.exec(text);
    if (timeCmd) {
      const fmt = timeCmd[1]?.toLowerCase();
      if (!fmt) { writeLine(dim(`  Time format: ${prefs.timeFormat} (${TIME_FORMATS.join('|')})`)); return; }
      if (!TIME_FORMATS.includes(fmt)) { writeLine(yellow(`  Use: /time ${TIME_FORMATS.join('|')}`)); return; }
      prefs.timeFormat = fmt;
      persistPrefs();
      writeLine(green(`  Time format set to ${fmt}.`));
      return;
    }
    const namesCmd = /^\/names(?:\s+(\S+))?$/i.exec(text);
    if (namesCmd) {
      const fmt = namesCmd[1]?.toLowerCase();
      if (!fmt) { writeLine(dim(`  Author format: ${prefs.nameFormat} (${NAME_FORMATS.join('|')})`)); return; }
      if (!NAME_FORMATS.includes(fmt)) { writeLine(yellow(`  Use: /names ${NAME_FORMATS.join('|')}`)); return; }
      prefs.nameFormat = fmt;
      persistPrefs();
      writeLine(green(`  Author format set to ${fmt}.`));
      return;
    }
    const threadCmd = /^\/(?:thread|t)(?:\s+(\S+))?$/i.exec(text);
    if (threadCmd) {
      const target = resolveTarget(threadCmd[1]);
      if (!target) { writeLine(dim('  No message found.')); return; }
      const chain = buildThread(chat.all(), target.id);
      if (!chain.length) { writeLine(dim('  No thread found.')); return; }
      writeLine(dim(`  ─── thread #${numById.get(target.id) || '?'} ───`));
      for (const item of chain) {
        if (item.kind === 'missing') { writeLine(dim('  ↑ (earlier parent not loaded)')); continue; }
        const m = item.msg;
        const mark = item.kind === 'ancestor' ? dim('  ↑ ') : item.kind === 'focus' ? bold(cyan('  ● ')) : dim('  ↳ ');
        const num = numById.get(m.id) ? dim(`#${numById.get(m.id)} `) : '';
        const who = formatAuthorLabel(authorOf(m), prefs.nameFormat);
        const tsStr = dim(formatTimestamp(msOf(m.created_at), prefs.timeFormat));
        const body = sanitize(m.text || '').replace(/\s+/g, ' ').trim();
        writeLine(`${mark}${tsStr} ${num}${bold(who)}: ${body}`);
      }
      return;
    }
    const richMeta = (p) => {
      const bits = [];
      if (p.doing) bits.push(sanitize(p.doing).replace(/\s+/g, ' ').trim());
      if (Array.isArray(p.party) && p.party.length === 2) bits.push(`(${p.party[0]}/${p.party[1]})`);
      if (typeof p.since === 'number') {
        const m = Math.floor((Date.now() - p.since) / 60_000);
        if (m >= 1) bits.push(m < 60 ? `${m}m` : `${Math.floor(m / 60)}h`);
      }
      return bits.length ? dim(` · ${bits.join(' ')}`) : '';
    };
    const statusBadge = (h, st) => {
      if (st === 'away') return ` ${yellow('(away)')}`;
      if (st === 'busy') return ` ${red('(busy)')}`;
      return '';
    };
    if (text === '/who') {
      const handles = await refreshTags();
      const active = (handles || []).filter(h => tagsByHandle.get(h)?.length);
      if (!active.length) writeLine(dim('  No live tags for recent chatters right now.'));
      else writeLine(active.map((h) => {
        const st = statusByHandle.get(h);
        const busy = st === 'busy';
        return `  ${nameColor(h, h === session.handle)}${statusBadge(h, st)} ${tagsByHandle.get(h).map((p) => `${busy ? hexBadge(p.tag, p.colour, null) : gameLinks(p)}${richMeta(p)}`).join(' ')}`;
      }).join('\n'));
      return;
    }
    const stCmd = /^\/status(?:\s+(\S+))?$/i.exec(text);
    if (stCmd) {
      const want = stCmd[1]?.toLowerCase();
      if (!want) {
        writeLine(dim(`  Status: ${myStatus} · usage: /status online|away|busy|invisible`));
        return;
      }
      if (!['online', 'away', 'busy', 'invisible'].includes(want)) {
        writeLine(yellow('  Use /status online, away, busy, or invisible.'));
        return;
      }
      const res = await activeHub.setStatus(session.cliToken, want);
      if (!res.ok) { writeLine(yellow('  Could not update status with 777.')); return; }
      myStatus = res.data?.effective || want;
      if (want === 'busy') writeLine(red('  Status set to busy (alerts silenced, Join links hidden).'));
      else if (want === 'invisible') writeLine(dim('  Status set to invisible (hidden everywhere).'));
      else if (want === 'away') writeLine(yellow('  Status set to away.'));
      else writeLine(green('  Status set to online.'));
      return;
    }
    if (text === '/presence' || text === '/presence on' || text === '/presence off') {
      presenceOn = text === '/presence on' ? true : text === '/presence off' ? false : !presenceOn;
      const result = await (presenceOn ? activeHub.ping(session.cliToken) : activeHub.leave(session.cliToken));
      if (!result.ok) { writeLine(yellow('  Could not confirm presence with 777.')); return; }
      if (presenceOn) {
        writeLine(green('  Presence on (7CLI tag and live count active).'));
      } else {
        writeLine(dim('  Presence off (7CLI tag hidden, not counted).'));
      }
      return;
    }
    if (text === '/rpc' || text === '/rpc on' || text === '/rpc off') {
      const want = text === '/rpc on' ? true : text === '/rpc off' ? false : !rpcOn;
      if (want) {
        rpcOn = rpc.start();
        if (rpcOn) writeLine(green('  Discord Rich Presence on.'));
      } else {
        rpc.stop();
        rpcOn = false;
        writeLine(dim('  Discord Rich Presence off.'));
      }
      return;
    }
    if (text === '/images' || text === '/images on' || text === '/images off') {
      autoImages = text === '/images on' ? true : text === '/images off' ? false : !autoImages;
      writeLine(autoImages ? green('  Inline image previews on.') : dim('  Inline image previews off (use /view <n>).'));
      return;
    }
    if (text === '/logout') {
      await activeHub.logout(session.cliToken);
      clearSession(file);
      writeLine('  Signed out.');
      await shutdown(0);
      return;
    }

    // --- Filters, alerts, search, profile ---
    const findM = /^\/find\s+(.+)$/i.exec(text);
    if (findM) {
      const q = findM[1].trim().toLowerCase();
      const hits = chat.all().filter(visible).filter((m) => String(m.text || '').toLowerCase().includes(q) || authorOf(m).handle.includes(q.replace(/^~/, ''))).slice(-20);
      if (!hits.length) writeLine(dim(`  No matches for "${findM[1].trim()}".`));
      else for (const m of hits) { const b = formatBlock(m, { forceHeader: true }); if (b.text) writeLine(b.text); }
      return;
    }

    const uM = /^\/u\s+~?([a-z0-9_.-]+)$/i.exec(text);
    if (uM) {
      const h = uM[1].toLowerCase();
      const r = await activeHub.where([h]);
      const live = r.ok && Array.isArray(r.data?.where?.[h]) ? r.data.where[h] : [];
      const st = r.ok ? r.data?.status?.[h] : null;
      const busy = st === 'busy';
      const badges = live.filter((p) => p?.tag).map((p) => `${busy ? hexBadge(p.tag, p.colour, null) : gameLinks(p)}${richMeta(p)}`).join(' ');
      const hubLink = `${HUB_URL.replace(/\/$/, '')}/u/${encodeURIComponent(h)}`;
      const rnLink = `${SITE_URL}/~${encodeURIComponent(h)}`;
      const joinUrl = busy ? null : live.map((p) => joinURL(p)).find(Boolean);
      const joinLine = joinUrl ? `\n  ${dim('join:')} ${osc8(joinUrl, cyan(joinUrl), NO_COLOR)}` : '';
      writeLine(`  ${nameColor(h, h === session.handle)}${statusBadge(h, st)} ${badges || dim('(offline)')}${joinLine}\n  ${dim('777:')} ${osc8(hubLink, cyan(hubLink), NO_COLOR)}\n  ${dim('rn: ')} ${osc8(rnLink, cyan(rnLink), NO_COLOR)}`);
      return;
    }

    const muteM = /^\/mute\s+(\S+)(?:\s+(\S+))?$/i.exec(text);
    if (muteM) {
      let target = muteM[1].replace(/^[@~]/, '').toLowerCase();
      if (/^#?\d+$/.test(target)) {
        const msgId = idByNum.get(parseInt(target.replace(/^#/, ''), 10));
        const msg = msgId ? chat.get(msgId) : null;
        if (!msg) { writeLine(yellow(`  No message ${muteM[1]}.`)); return; }
        target = authorOf(msg).handle;
      }
      const mode = muteM[2]?.toLowerCase();
      if (mode && !MODES.includes(mode)) { writeLine(yellow(`  Modes: ${MODES.join(', ')}`)); return; }
      const prev = prefs.muted[target] || {};
      const nextEntry = { ...(prev.files ? { files: true } : {}), ...(mode ? { mode } : prev.mode ? { mode: prev.mode } : {}) };
      prefs.muted[target] = nextEntry;
      persistPrefs();
      writeLine(green(`  Muted ~${target}${mode ? ` (${mode})` : ''}.`));
      return;
    }

    const unmuteM = /^\/unmute\s+[@~]?(\S+)$/i.exec(text);
    if (unmuteM) {
      const h = unmuteM[1].toLowerCase();
      if (!prefs.muted[h]) { writeLine(dim(`  ~${h} is not muted.`)); return; }
      delete prefs.muted[h];
      persistPrefs();
      writeLine(green(`  Unmuted ~${h}.`));
      return;
    }

    const mfM = /^\/mute-files\s+[@~]?(\S+)(?:\s+(on|off))?$/i.exec(text);
    if (mfM) {
      const h = mfM[1].toLowerCase();
      const prev = prefs.muted[h];
      const cur = !!prev?.files;
      const next = mfM[2] ? mfM[2].toLowerCase() === 'on' : !cur;
      if (next) {
        prefs.muted[h] = prev && !prev.filesOnly ? { ...prev, files: true } : { files: true, filesOnly: true };
      } else if (prev?.filesOnly) {
        delete prefs.muted[h];
      } else if (prev) {
        delete prev.files;
      }
      persistPrefs();
      writeLine(green(`  Permanent attachment hide for ~${h}: ${next ? 'on' : 'off'}.`));
      return;
    }

    const blockM = /^\/block\s+(?:(-w)\s+)?(.+)$/i.exec(text);
    if (blockM) {
      const whole = !!blockM[1];
      const word = blockM[2].trim().toLowerCase();
      const existing = prefs.keywords.find((k) => k.word === word);
      if (existing) existing.whole = whole;
      else prefs.keywords.push({ word, whole });
      persistPrefs();
      writeLine(green(`  Blocked "${word}" (${whole ? 'whole word' : 'contains'}).`));
      return;
    }

    const unblockM = /^\/unblock\s+(.+)$/i.exec(text);
    if (unblockM) {
      const word = unblockM[1].trim().toLowerCase();
      const before = prefs.keywords.length;
      prefs.keywords = prefs.keywords.filter((k) => k.word !== word);
      if (prefs.keywords.length === before) { writeLine(dim(`  "${word}" is not blocked.`)); return; }
      persistPrefs();
      writeLine(green(`  Unblocked "${word}".`));
      return;
    }

    const peekM = /^\/peek(?:\s+(\S+))?$/i.exec(text);
    if (peekM) {
      const numbered = /^#?\d+$/.test(peekM[1]);
      const msg = resolveTarget(peekM[1], (m) => numbered || filterFor(m).filtered || mediaOf(m, SITE_URL).length > 0);
      if (!msg) { writeLine(yellow('  No filtered message found.')); return; }
      const b = formatBlock(msg, { forceHeader: true, bypassFilter: true });
      if (b.text) writeLine(dim('  [peek] ') + b.text);
      return;
    }

    if (text === '/muted' || text === '/stats') {
      const st = avoidedStats(prefs);
      const users = Object.entries(prefs.muted).map(([h, v]) => `~${h}${v.mode ? `(${v.mode})` : ''}${v.filesOnly ? '[files-only]' : v.files ? '[no-files]' : ''}`);
      const kws = prefs.keywords.map((k) => `${k.word}${k.whole ? '[word]' : ''}`);
      writeLine([
        `  Filter: mode=${bold(prefs.mode)} · ${prefs.paused ? yellow('paused') : green('active')} · hide-files=${prefs.hideFiles ? 'on' : 'off'}`,
        `  Coal avoided: ${st.day} (24h) · ${st.week} (7d) · ${st.total} (all time)`,
        `  Muted (${users.length}): ${users.length ? users.join(', ') : dim('none')}`,
        `  Keywords (${kws.length}): ${kws.length ? kws.join(', ') : dim('none')}`,
      ].join('\n'));
      return;
    }

    if (text === '/pause' || text === '/filter pause' || text === '/filter resume') {
      prefs.paused = text === '/filter pause' ? true : text === '/filter resume' ? false : !prefs.paused;
      persistPrefs();
      writeLine(prefs.paused ? yellow('  Filtering paused.') : green('  Filtering resumed.'));
      return;
    }

    const fModeM = /^\/filter\s+mode\s+(\S+)$/i.exec(text);
    if (fModeM) {
      const mode = fModeM[1].toLowerCase();
      if (!MODES.includes(mode)) { writeLine(yellow(`  Modes: ${MODES.join(', ')}`)); return; }
      prefs.mode = mode;
      persistPrefs();
      writeLine(green(`  Filter mode set to ${mode}.`));
      return;
    }

    const fFilesM = /^\/filter\s+files(?:\s+(on|off))?$/i.exec(text);
    if (fFilesM) {
      prefs.hideFiles = fFilesM[1] ? fFilesM[1].toLowerCase() === 'on' : !prefs.hideFiles;
      persistPrefs();
      writeLine(green(`  Hide attachments for muted users: ${prefs.hideFiles ? 'on' : 'off'}.`));
      return;
    }

    const expM = /^\/export(?:\s+(.+))?$/i.exec(text);
    if (expM) {
      const force = /^--force(?:\s|$)/.test(expM[1] || '');
      const dest = filterPath(expM[1]?.replace(/^--force(?:\s+|$)/, '') || '7cli-filters.json');
      try {
        const filters = exportFilters(prefs);
        if (force) savePrefs(filters, dest);
        else writeFileSync(dest, JSON.stringify(filters, null, 2) + '\n', { flag: 'wx', mode: 0o600 });
        writeLine(green(`  Exported filters to ${dest}.`));
      } catch (e) { writeLine(red(`  Export failed: ${e.message}`)); }
      return;
    }

    const impM = /^\/import\s+(.+)$/i.exec(text);
    if (impM) {
      try {
        const raw = JSON.parse(readFileSync(filterPath(impM[1]), 'utf8'));
        const candidate = { ...prefs };
        const added = importFilters(candidate, raw);
        savePrefs(candidate, prefFile);
        Object.assign(prefs, candidate);
        writeLine(green(`  Imported ${added.users} user(s) and ${added.keywords} keyword(s).`));
      } catch (e) { writeLine(red(`  Import failed: ${e.message}`)); }
      return;
    }

    const alertM = /^\/alert(?:\s+(add|del|list)(?:\s+(.+))?)?$/i.exec(text);
    if (alertM) {
      const sub = (alertM[1] || 'list').toLowerCase();
      const w = (alertM[2] || '').trim().toLowerCase();
      if (sub === 'add' && w) {
        if (!prefs.alerts.includes(w)) prefs.alerts.push(w);
        persistPrefs();
        writeLine(green(`  Alert word added: "${w}".`));
      } else if (sub === 'del' && w) {
        prefs.alerts = prefs.alerts.filter((x) => x !== w);
        persistPrefs();
        writeLine(green(`  Alert word removed: "${w}".`));
      } else {
        writeLine(`  Alert words: ${prefs.alerts.length ? prefs.alerts.join(', ') : dim('none')} (bell: ${prefs.bell ? 'on' : 'off'})`);
      }
      return;
    }

    const bellM = /^\/bell(?:\s+(on|off))?$/i.exec(text);
    if (bellM) {
      prefs.bell = bellM[1] ? bellM[1].toLowerCase() === 'on' : !prefs.bell;
      persistPrefs();
      writeLine(green(`  Terminal bell: ${prefs.bell ? 'on' : 'off'}.`));
      return;
    }

    const notifyM = /^\/notify(?:\s+(on|off))?$/i.exec(text);
    if (notifyM) {
      prefs.notify = notify = notifyM[1] ? notifyM[1].toLowerCase() === 'on' : !notify;
      persistPrefs();
      writeLine(green(`  Desktop notifications: ${prefs.notify ? 'on' : 'off'}.`));
      return;
    }

    const logM = /^\/log(?:\s+(.+))?$/i.exec(text);
    if (logM) {
      const arg = (logM[1] || '').trim();
      if (!arg) prefs.log = !logging;
      else if (arg.toLowerCase() === 'on') prefs.log = true;
      else if (arg.toLowerCase() === 'off') prefs.log = false;
      else { prefs.logPath = arg; prefs.log = true; }
      persistPrefs();
      logging = prefs.log;
      const target = prefs.logPath || defaultLogPath();
      writeLine(prefs.log ? green(`  Chat log on (${target}).`) : dim('  Chat log off.'));
      return;
    }

    const jumpM = /^\/(?:jump|j|show)(?:\s+(\S+))?$/i.exec(text);
    if (jumpM) {
      const msg = resolveTarget(jumpM[1], (m) => visible(m) && !!m.reply_to_id) || resolveTarget(jumpM[1]);
      if (!msg) { writeLine(yellow('  No matching message found.')); return; }
      if (msg.reply_to_id) {
        let orig = chat.get(String(msg.reply_to_id));
        if (!orig) {
          writeLine(dim('  Searching older messages...'));
          let tries = 5;
          while (!orig && chat.more && tries-- > 0) {
            if (!await chat.older()) break;
            orig = chat.get(String(msg.reply_to_id));
          }
        }
        if (!orig) { writeLine(dim('  Original message not found in recent history.')); return; }
        const b = formatBlock(orig, { forceHeader: true });
        writeLine(b.text ? dim('  [original] ') + b.text : dim('  Original hidden by filters.'));
      } else {
        const b = formatBlock(msg, { forceHeader: true });
        if (b.text) writeLine(b.text);
      }
      return;
    }

    const pokeM = /^\/poke\s+[@~]?([a-z0-9_.-]+)$/i.exec(text);
    if (pokeM) {
      const h = pokeM[1].toLowerCase();
      const r = await chat.call('POST', `/users/${encodeURIComponent(h)}/poke`);
      if (r.ok) writeLine(green(`  Poked ~${h}.`));
      else writeLine(red(`  Poke failed (${r.status || 'network'}).`));
      return;
    }

    const frM = /^\/(friend|accept)\s+[@~]?([a-z0-9_.-]+)$/i.exec(text);
    if (frM) {
      const act = frM[1].toLowerCase();
      const h = frM[2].toLowerCase();
      const r = await chat.call('POST', act === 'accept' ? '/friendship/accept' : '/friendship/request', { username: h });
      if (r.ok) writeLine(green(act === 'accept' ? `  Accepted friend request from ~${h}.` : `  Friend request sent to ~${h}.`));
      else writeLine(red(`  Request failed (${r.status || 'network'}).`));
      return;
    }

    const trophyM = /^\/(?:trophy|beetle)(?:\s+[@~]?([a-z0-9_.-]+))?$/i.exec(text);
    if (trophyM) {
      const h = (trophyM[1] || session.handle).toLowerCase();
      const url = `${SITE_URL}/api/beetle/trophy/~${encodeURIComponent(h)}/shelf`;
      writeLine(`  ${nameColor(h, h === session.handle)} ${dim('BeetleGame shelf:')} ${osc8(url, cyan(shortMediaLabel(url)), NO_COLOR)}`);
      const r = await renderImage(url, { apiBase: API_URL, cols: Math.min(44, wrapWidth()), noColor: NO_COLOR });
      if (r.ok) writeLine(r.output);
      return;
    }

    const fmtCd = (ms) => {
      if (!ms || ms <= 0) return green('ready');
      const s = Math.ceil(ms / 1000);
      const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
      return yellow([h && `${h}h`, m && `${m}m`, (sec || (!h && !m)) && `${sec}s`].filter(Boolean).join(' '));
    };

    const prettyItem = (k) => String(k).replace(/_/g, ' ').replace(/\b\w/g, (c) => c.toUpperCase());

    async function runBeetleAction(v1Action, label) {
      const before = await chat.call('GET', '/me/beetle');
      const invBefore = (before.ok && before.data?.inventory) || {};
      const r = await chat.call('POST', `/me/beetle/actions/${v1Action}`, {});
      if (!r.ok) {
        const err = r.data?.error || r.data || {};
        if (err.code === 'insufficient_scope' || r.status === 403) {
          writeLine(yellow('  Missing beetle scope — run /logout and sign in again.'));
        } else if (err.cooldownMs > 0) {
          writeLine(yellow(`  ${label} on cooldown — ${fmtCd(err.cooldownMs)} remaining.`));
        } else {
          writeLine(yellow(`  ${err.message || `${label} failed (${r.status || 'network'}).`}`));
        }
        return;
      }
      const d = r.data || {};
      if (d.success === false) {
        if (d.cooldownMs > 0) writeLine(yellow(`  ${label} on cooldown — ${fmtCd(d.cooldownMs)} remaining.`));
        else writeLine(yellow(`  ${d.message || `${label} failed.`}`));
        return;
      }
      if (v1Action === 'claim-cheese') {
        const res = d.result || d;
        const streak = res.streak != null ? ` · 🔥 Streak ${res.streak}` : '';
        const cheese = res.cheese != null ? ` +${res.cheese} cheese` : '';
        writeLine(green(`  ✓ ${label}${cheese}${streak}`));
        return;
      }
      const after = await chat.call('GET', '/me/beetle');
      const invAfter = (after.ok && after.data?.inventory) || {};
      const gained = Object.keys(invAfter)
        .filter((k) => (invAfter[k] || 0) - (invBefore[k] || 0) > 0)
        .map((k) => {
          const diff = (invAfter[k] || 0) - (invBefore[k] || 0);
          return diff > 1 ? `${prettyItem(k)} ×${diff}` : prettyItem(k);
        });
      if (gained.length) writeLine(green(`  ✓ ${label} — ${gained.join(', ')}`));
      else if (v1Action === 'hunt') writeLine(dim(`  ✓ ${label} — no beetles this time`));
      else writeLine(green(`  ✓ ${label}`));
    }

    if (text === '/claim') { await runBeetleAction('catch', 'Claim Beetle'); return; }
    if (text === '/hunt') { await runBeetleAction('hunt', 'Beetle Hunt'); return; }
    if (text === '/ubc' || text === '/cheese') { await runBeetleAction('claim-cheese', 'Claim UBC'); return; }
    if (text === '/junk' || text === '/faucet') { await runBeetleAction('claim-junk', 'Junk Faucet'); return; }
    if (text === '/cd' || text === '/cooldowns') {
      const r = await chat.call('GET', '/me/beetle');
      if (!r.ok) {
        writeLine(r.status === 403 ? yellow('  Missing beetle scope — run /logout and sign in again.') : red(`  Could not load beetle status (${r.status || 'network'}).`));
        return;
      }
      const cds = r.data?.cooldowns || {};
      writeLine([
        `  ${bold('BeetleGame cooldowns:')}`,
        `  /claim  ${fmtCd(cds.catchBeetle)}`,
        `  /hunt   ${fmtCd(cds.beetleHunt)}`,
        `  /ubc    ${fmtCd(cds.claimUBC)}`,
        `  /junk   ${fmtCd(cds.junkFaucet)}`,
      ].join('\n'));
      return;
    }

    const view = /^\/(?:view|img)(?:\s+(\S+))?$/i.exec(text);
    if (view) {
      const msg = resolveTarget(view[1], (m) => visible(m) && !filterFor(m).hideFiles && mediaOf(m, SITE_URL).length > 0);
      if (!msg) { writeLine(dim('  No image found.')); return; }
      await previewMessageImages(msg, numById.get(msg.id) || 0);
      return;
    }

    const open = /^\/open(?:\s+(\S+))?$/i.exec(text);
    if (open) {
      const msg = resolveTarget(open[1], (m) => visible(m) && !filterFor(m).hideFiles && !!firstUrlIn(m, SITE_URL));
      const url = msg ? firstUrlIn(msg, SITE_URL) : null;
      if (!url) { writeLine(dim('  No image or link found.')); return; }
      openBrowser(url);
      writeLine(dim(`  Opened ${url}`));
      return;
    }

    if (/^\/r(?:eply)?\s+(?:[@~][a-z0-9_.-]+|#\d+)$/i.test(text)) {
      writeLine(yellow('  Use /r [~user] <text>.'));
      return;
    }
    const rep = /^\/r(?:eply)?\s+(?:([@~][a-z0-9_.-]+|#\d+)\s+)?(.+)$/is.exec(text);
    if (rep) {
      const target = resolveTarget(rep[1], (m) => visible(m) && (rep[1] || authorOf(m).handle !== session.handle));
      if (!target) { writeLine(yellow('  No message to reply to.')); return; }
      const res = await chat.send(rep[2], target.id);
      if (!res.ok) writeLine(red(res.error || `  Send failed (${res.status || 'network'}).`));
      return;
    }

    const rx = /^\/react\s+(?:([@~][a-z0-9_.-]+|#\d+)\s+)?(\S+)$/i.exec(text);
    if (rx) {
      const target = resolveTarget(rx[1]);
      if (!target) { writeLine(yellow('  No message to react to.')); return; }
      const idx = /^[1-5]$/.test(rx[2]) ? Number(rx[2]) : 0;
      const emoji = idx >= 1 && idx <= EMOJI.length ? EMOJI[idx - 1] : rx[2];
      if (!EMOJI.includes(emoji)) { writeLine(yellow(`  Use 1-5 or one of: ${EMOJI.join(' ')}`)); return; }
      const already = !!(target.reactions || []).find((r) => r.emoji === emoji && r.mine);
      const res = await chat.react(target.id, emoji, !already);
      if (!res.ok) writeLine(red(`  Reaction failed (${res.status || 'network'}).`));
      else if (presenceOn) void activeHub.react(session.cliToken, target.id, emoji, !already);
      return;
    }

    const res = await chat.send(text);
    if (!res.ok) writeLine(red(res.error || `  Send failed (${res.status || 'network'}).`));
    rl.prompt();
  });
}

main().catch((error) => {
  console.error(red(error.message));
  process.exit(1);
});
