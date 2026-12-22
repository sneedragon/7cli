// Zero-dependency Discord Rich Presence bridge for 777.network.
// Talks to local Discord desktop over IPC (Unix socket on Linux/macOS, named pipe on Windows)
// and mirrors a player's live 777.network game status (/api/where) to their Discord profile.
import net from 'node:net';
import { randomUUID } from 'node:crypto';
import { join } from 'node:path';

// Replace with your Discord Application ID from https://discord.com/developers/applications
export const DEFAULT_CLIENT_ID = '';

const OP_HANDSHAKE = 0;
const OP_FRAME = 1;
const OP_CLOSE = 2;
const OP_PING = 3;
const OP_PONG = 4;

export function encodeFrame(op, payload) {
  const data = Buffer.from(JSON.stringify(payload), 'utf8');
  const buf = Buffer.allocUnsafe(8 + data.length);
  buf.writeInt32LE(op, 0);
  buf.writeInt32LE(data.length, 4);
  data.copy(buf, 8);
  return buf;
}

export function ipcPaths(platform = process.platform, env = process.env) {
  if (platform === 'win32') {
    return Array.from({ length: 10 }, (_, i) => `\\\\?\\pipe\\discord-ipc-${i}`);
  }
  const bases = [
    env.XDG_RUNTIME_DIR,
    env.TMPDIR,
    env.TMP,
    env.TEMP,
    '/tmp',
  ].filter(Boolean);
  const dirs = [];
  for (const b of new Set(bases)) {
    dirs.push(b);
    dirs.push(join(b, 'app', 'com.discordapp.Discord'));
    dirs.push(join(b, 'snap.discord'));
  }
  const out = [];
  for (const d of dirs) {
    for (let i = 0; i < 10; i++) out.push(join(d, `discord-ipc-${i}`));
  }
  return out;
}

function safeHttps(u) {
  if (typeof u !== 'string') return null;
  try {
    const p = new URL(u);
    return p.protocol === 'https:' ? p.href : null;
  } catch {
    return null;
  }
}

// Pick the best active game (ignoring the hub itself and 7cli unless nothing else is active?
// No — only real games so Discord shows actual games, not browsing 777.network).
export function pickGame(games) {
  if (!Array.isArray(games)) return null;
  return games.find((g) => g && g.id && g.id !== 'hub' && g.id !== '7cli') || null;
}

export function buildActivity(handle, game, hubUrl = 'https://sevensevenseven.net') {
  if (!game) return null;
  const cleanHandle = String(handle || '').replace(/^[~@]/, '').toLowerCase();
  const base = hubUrl.replace(/\/$/, '');
  const details = String(game.name || game.id).slice(0, 128);
  const partyTxt = Array.isArray(game.party) && game.party.length === 2 ? `(${game.party[0]}/${game.party[1]})` : '';
  const stateParts = [game.doing ? String(game.doing).trim() : '', partyTxt].filter(Boolean);
  const state = (stateParts.join(' ') || 'Playing on 777.network').slice(0, 128);

  const activity = {
    details,
    state,
    assets: {
      large_image: 'logo',
      large_text: '777.network',
    },
  };

  if (typeof game.since === 'number' && Number.isFinite(game.since)) {
    activity.timestamps = { start: Math.floor(game.since / 1000) };
  }

  const buttons = [];
  const joinUrl = safeHttps(game.join);
  const gameUrl = safeHttps(game.url);
  if (joinUrl) {
    const full = Array.isArray(game.party) && game.party[0] >= game.party[1];
    buttons.push({ label: full ? 'Room full' : 'Join game', url: joinUrl });
  } else if (gameUrl) {
    buttons.push({ label: 'Open game', url: gameUrl });
  }
  if (cleanHandle) {
    buttons.push({ label: '777.network Profile', url: `${base}/u/${encodeURIComponent(cleanHandle)}` });
  }
  if (buttons.length) activity.buttons = buttons.slice(0, 2);

  return activity;
}

export class DiscordIPC {
  constructor({ clientId, socketPath, onState } = {}) {
    this.clientId = String(clientId || '').trim();
    this.socketPath = socketPath || null;
    this.onState = onState || (() => {});
    this.sock = null;
    this.ready = false;
    this.buf = Buffer.alloc(0);
  }

  async connect() {
    if (!this.clientId) throw new Error('Missing Discord Application ID (set DISCORD_CLIENT_ID or --client-id).');
    if (this.sock && this.ready) return true;
    const candidates = this.socketPath ? [this.socketPath] : ipcPaths();
    for (const p of candidates) {
      const ok = await this._tryConnect(p);
      if (ok) return true;
    }
    return false;
  }

  _tryConnect(path) {
    return new Promise((resolve) => {
      let settled = false;
      const done = (v) => { if (!settled) { settled = true; resolve(v); } };
      const sock = net.createConnection(path);
      const timer = setTimeout(() => { sock.destroy(); done(false); }, 1500);

      sock.once('error', () => { clearTimeout(timer); done(false); });
      sock.once('connect', () => {
        this.sock = sock;
        this.buf = Buffer.alloc(0);
        sock.on('data', (chunk) => {
          this.buf = Buffer.concat([this.buf, chunk]);
          while (this.buf.length >= 8) {
            const op = this.buf.readInt32LE(0);
            const len = this.buf.readInt32LE(4);
            if (len < 0 || len > 1_000_000) { sock.destroy(); return; }
            if (this.buf.length < 8 + len) break;
            const raw = this.buf.subarray(8, 8 + len).toString('utf8');
            this.buf = this.buf.subarray(8 + len);
            let msg = null;
            try { msg = JSON.parse(raw); } catch {}
            if (op === OP_PING) {
              try { sock.write(encodeFrame(OP_PONG, msg || {})); } catch {}
            } else if (op === OP_FRAME && msg?.evt === 'READY') {
              clearTimeout(timer);
              this.ready = true;
              this.onState('connected', msg.data?.user?.username || '');
              done(true);
            } else if (op === OP_CLOSE) {
              sock.destroy();
            }
          }
        });
        sock.once('close', () => {
          clearTimeout(timer);
          const wasReady = this.ready;
          this.ready = false;
          if (this.sock === sock) this.sock = null;
          if (wasReady) this.onState('disconnected');
          done(false);
        });
        try {
          sock.write(encodeFrame(OP_HANDSHAKE, { v: 1, client_id: this.clientId }));
        } catch {
          sock.destroy();
          done(false);
        }
      });
    });
  }

  setActivity(activity) {
    if (!this.sock || !this.ready) return false;
    try {
      this.sock.write(encodeFrame(OP_FRAME, {
        cmd: 'SET_ACTIVITY',
        args: { pid: process.pid, activity: activity || null },
        nonce: randomUUID(),
      }));
      return true;
    } catch {
      return false;
    }
  }

  close() {
    if (this.sock) {
      if (this.ready) this.setActivity(null);
      try { this.sock.end(); } catch {}
      this.sock = null;
      this.ready = false;
    }
  }
}

export class DiscordBridge {
  constructor({ handle, clientId = process.env.DISCORD_CLIENT_ID || DEFAULT_CLIENT_ID, hubUrl = 'https://sevensevenseven.net', intervalMs = 20_000, fetch: f = globalThis.fetch, log = () => {} } = {}) {
    this.handle = String(handle || '').replace(/^[~@]/, '').toLowerCase();
    this.clientId = String(clientId || '').trim();
    this.hubUrl = hubUrl.replace(/\/$/, '');
    this.intervalMs = Math.max(5_000, intervalMs);
    this.fetch = f;
    this.log = log;
    this.ipc = new DiscordIPC({
      clientId: this.clientId,
      onState: (st, who) => {
        if (st === 'connected') this.log(`Discord RPC connected${who ? ` (${who})` : ''}.`);
        if (st === 'disconnected') this.log('Discord RPC disconnected; will retry.');
      },
    });
    this.timer = null;
    this.lastJson = '';
    this.warnedNoDiscord = false;
  }

  async fetchActivity() {
    const r = await this.fetch(`${this.hubUrl}/api/where`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ handles: [this.handle] }),
      signal: AbortSignal.timeout(10_000),
    });
    if (!r.ok) return undefined;
    const data = await r.json().catch(() => null);
    const game = pickGame(data?.where?.[this.handle]);
    return buildActivity(this.handle, game, this.hubUrl);
  }

  async tick() {
    if (!this.clientId) return;
    if (!this.ipc.ready) {
      const ok = await this.ipc.connect();
      if (!ok) {
        if (!this.warnedNoDiscord) {
          this.warnedNoDiscord = true;
          this.log('Waiting for local Discord desktop app...');
        }
        return;
      }
      this.warnedNoDiscord = false;
      this.lastJson = '';
    }
    let act;
    try { act = await this.fetchActivity(); } catch { return; }
    if (act === undefined) return;
    const sig = JSON.stringify(act);
    if (sig === this.lastJson) return;
    this.lastJson = sig;
    this.ipc.setActivity(act);
    if (act) this.log(`Discord status: ${act.details} — ${act.state}`);
    else this.log('Discord status cleared (not in a game).');
  }

  start() {
    if (!this.clientId) {
      this.log('Discord RPC needs an Application ID (set DISCORD_CLIENT_ID or --rpc-id <id>).');
      return false;
    }
    if (this.timer) return true;
    void this.tick();
    this.timer = setInterval(() => { void this.tick(); }, this.intervalMs);
    return true;
  }

  stop() {
    if (this.timer) { clearInterval(this.timer); this.timer = null; }
    this.ipc.close();
    this.lastJson = '';
  }
}
