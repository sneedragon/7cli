import { execFile, execFileSync } from 'node:child_process';

const MAX_BYTES = 10 * 1024 * 1024;
const ALLOWED_HOSTS = ['remilia.net', 'pbs.twimg.com', 'i.imgur.com'];

const hasCmdCache = new Map();
function hasCmd(name) {
  if (hasCmdCache.has(name)) return hasCmdCache.get(name);
  try {
    execFileSync(process.platform === 'win32' ? 'where' : 'which', [name], { stdio: 'ignore' });
    hasCmdCache.set(name, true);
    return true;
  } catch {
    hasCmdCache.set(name, false);
    return false;
  }
}

export function supportsKitty(env = process.env) {
  if (env.NO_COLOR) return false;
  if (env.KITTY_WINDOW_ID) return true;
  const term = String(env.TERM || '').toLowerCase();
  const prog = String(env.TERM_PROGRAM || '').toLowerCase();
  return term.includes('kitty') || prog === 'ghostty' || prog === 'wezterm';
}

export function supportsITerm2(env = process.env) {
  if (env.NO_COLOR) return false;
  const prog = String(env.TERM_PROGRAM || '').toLowerCase();
  const lc = String(env.LC_TERMINAL || '').toLowerCase();
  return prog === 'iterm.app' || prog === 'wezterm' || lc === 'iterm2';
}

export function iTerm2TransmitImage(buf, cols = 44) {
  const b64 = buf.toString('base64');
  return `\x1b]1337;File=inline=1;size=${buf.length};width=${cols};preserveAspectRatio=1:${b64}\x07`;
}

export function resolveMediaUrl(raw, siteBase = 'https://www.remilia.net') {
  if (typeof raw !== 'string' || !raw.trim()) return null;
  try {
    const u = new URL(raw.trim(), siteBase.replace(/\/$/, '') + '/');
    if (u.protocol !== 'https:' && u.protocol !== 'http:') return null;
    return u.href;
  } catch {
    return null;
  }
}

export function allowedMediaUrl(href, apiBase = 'https://www.remilia.net/api/v1') {
  try {
    const u = new URL(href);
    const api = new URL(apiBase);
    if (u.origin === api.origin) return true;
    if (u.protocol !== 'https:') return false;
    const h = u.hostname.toLowerCase();
    return ALLOWED_HOSTS.some((d) => h === d || h.endsWith('.' + d));
  } catch {
    return false;
  }
}

export function mediaOf(m, siteBase = 'https://www.remilia.net') {
  const items = [];
  for (const x of Array.isArray(m?.media) ? m.media : []) {
    if (!x || typeof x !== 'object') continue;
    const url = resolveMediaUrl(x.url, siteBase);
    const thumb = resolveMediaUrl(x.thumbnail_url, siteBase);
    if (!url && !thumb) continue;
    const kind = x.kind === 'video' ? 'video' : 'image';
    items.push({ kind, url: url || thumb, thumb: thumb || url });
  }
  return items;
}

export function firstUrlIn(m, siteBase = 'https://www.remilia.net') {
  const med = mediaOf(m, siteBase);
  if (med.length) return med[0].url;
  const match = /https?:\/\/[^\s<>()]+/.exec(String(m?.text || ''));
  return match ? resolveMediaUrl(match[0], siteBase) : null;
}

export function browserCommand(url, platform = process.platform) {
  const link = new URL(url);
  if (!['https:', 'http:'].includes(link.protocol)) throw new Error('Invalid web link');
  if (platform === 'win32') return ['rundll32.exe', ['url.dll,FileProtocolHandler', link.href]];
  return [platform === 'darwin' ? 'open' : 'xdg-open', [link.href]];
}

export function osc8(url, label, noColor = false) {
  if (noColor) return label;
  return `\x1b]8;;${url}\x1b\\${label}\x1b]8;;\x1b\\`;
}

export function shortMediaLabel(raw) {
  try {
    const u = new URL(raw);
    const host = u.hostname.replace(/^www\./, '');
    const parts = u.pathname.split('/').filter(Boolean);
    const file = parts.length ? decodeURIComponent(parts[parts.length - 1]).replace(/[\x00-\x1f\x7f-\x9f]/g, '') : '';
    if (!file) return host;
    const shortFile = file.length > 28 ? file.slice(0, 14) + '…' + file.slice(-10) : file;
    return parts.length > 1 ? `${host}/…/${shortFile}` : `${host}/${shortFile}`;
  } catch {
    return String(raw).slice(0, 32);
  }
}

async function fetchBytes(url, { userAgent = '7cli/0.1', fetch: fetcher = globalThis.fetch } = {}) {
  const r = await fetcher(url, {
    headers: { 'User-Agent': userAgent, Accept: 'image/*,*/*;q=0.8' },
    redirect: 'error',
    signal: AbortSignal.timeout(10_000),
  });
  if (!r.ok) return { ok: false, error: `HTTP ${r.status}` };
  const cl = Number(r.headers.get('content-length') || 0);
  if (cl > MAX_BYTES) return { ok: false, error: 'image too large' };
  const chunks = [];
  let total = 0;
  for await (const chunk of r.body) {
    total += chunk.length;
    if (total > MAX_BYTES) return { ok: false, error: 'image too large' };
    chunks.push(chunk);
  }
  return { ok: true, buf: Buffer.concat(chunks) };
}

function runPipe(cmd, args, input) {
  return new Promise((resolve) => {
    const child = execFile(cmd, args, { encoding: 'buffer', maxBuffer: MAX_BYTES, timeout: 10_000 }, (err, stdout) => {
      if (err) resolve(null);
      else resolve(stdout);
    });
    child.stdin.on('error', () => {});
    child.stdin.end(input);
  });
}

function isPng(buf) {
  return buf.length >= 8 && buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47;
}

function kittyTransmitPng(pngBuf, cols = 44) {
  const b64 = pngBuf.toString('base64');
  const CHUNK = 4096;
  let out = '';
  for (let i = 0; i < b64.length; i += CHUNK) {
    const part = b64.slice(i, i + CHUNK);
    const more = i + CHUNK < b64.length ? 1 : 0;
    const head = i === 0 ? `a=T,f=100,c=${cols},q=2,m=${more}` : `m=${more}`;
    out += `\x1b_G${head};${part}\x1b\\`;
  }
  return out;
}

async function halfBlockFromMagick(buf, maxW = 44, maxH = 24) {
  // Get scaled dimensions + raw RGB24 bytes in one pass via PPM (P6)
  const ppm = await runPipe('magick', ['-[0]', '-resize', `${maxW}x${maxH * 2}>`, '-depth', '8', 'ppm:-'], buf);
  if (!ppm || ppm.length < 16 || ppm[0] !== 0x50 || ppm[1] !== 0x36) return null;
  let i = 2;
  const nums = [];
  while (nums.length < 3 && i < ppm.length) {
    while (i < ppm.length && (ppm[i] <= 32 || ppm[i] === 35)) {
      if (ppm[i] === 35) while (i < ppm.length && ppm[i] !== 10) i++;
      else i++;
    }
    let s = '';
    while (i < ppm.length && ppm[i] > 32) s += String.fromCharCode(ppm[i++]);
    if (s) nums.push(parseInt(s, 10));
  }
  i++; // single whitespace after maxval
  const [w, h] = nums;
  if (!w || !h || i + w * h * 3 > ppm.length) return null;
  const px = (x, y) => {
    const o = i + (y * w + x) * 3;
    return [ppm[o], ppm[o + 1], ppm[o + 2]];
  };
  const lines = [];
  for (let y = 0; y < h; y += 2) {
    let line = '       ';
    for (let x = 0; x < w; x++) {
      const [r1, g1, b1] = px(x, y);
      if (y + 1 < h) {
        const [r2, g2, b2] = px(x, y + 1);
        line += `\x1b[38;2;${r1};${g1};${b1};48;2;${r2};${g2};${b2}m▀`;
      } else {
        line += `\x1b[38;2;${r1};${g1};${b1}m▀`;
      }
    }
    lines.push(line + '\x1b[0m');
  }
  return lines.join('\n');
}

export async function renderImage(url, { apiBase, cols = 44, noColor = false, fetch: fetcher = globalThis.fetch } = {}) {
  if (!allowedMediaUrl(url, apiBase)) return { ok: false, error: 'host not allowed for inline preview (use /open)' };
  const got = await fetchBytes(url, { fetch: fetcher })
    .catch(() => ({ ok: false, error: 'image could not be loaded' }));
  if (!got.ok) return { ok: false, error: got.error };
  const buf = got.buf;

  if (!noColor && supportsKitty()) {
    let png = isPng(buf) ? buf : null;
    if (!png && hasCmd('magick')) png = await runPipe('magick', ['-[0]', '-resize', '520x360>', 'png:-'], buf);
    if (!png && hasCmd('ffmpeg')) png = await runPipe('ffmpeg', ['-loglevel', 'quiet', '-i', 'pipe:0', '-frames:v', '1', '-f', 'image2pipe', '-vcodec', 'png', 'pipe:1'], buf);
    if (png && isPng(png)) return { ok: true, output: '       ' + kittyTransmitPng(png, Math.min(cols, 48)) };
  }

  if (!noColor && supportsITerm2() && buf.length <= 2 * 1024 * 1024) {
    return { ok: true, output: '       ' + iTerm2TransmitImage(buf, Math.min(cols, 48)) };
  }

  if (!noColor && hasCmd('chafa')) {
    const out = await runPipe('chafa', ['--size', `${Math.min(cols, 48)}x22`, '--animate=off', '-'], buf);
    if (out) {
      const text = out.toString('utf8').trimEnd().split('\n').map((l) => '       ' + l).join('\n');
      return { ok: true, output: text };
    }
  }

  if (!noColor && hasCmd('magick')) {
    const out = await halfBlockFromMagick(buf, Math.min(cols, 44), 18);
    if (out) return { ok: true, output: out };
  }

  return { ok: false, error: 'no inline renderer available (install chafa or ImageMagick, or use /open)' };
}
