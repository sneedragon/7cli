// Client for 777.network's CLI endpoints (/cli/*) and live game tags (/api/where).
export function joinURL(game) {
  if (!game || typeof game !== 'object') return null;
  const { url, join, party } = game;
  if (typeof join !== 'string' || !join || /[\\\s\x00-\x1f\x7f-\x9f]/.test(join) || join.startsWith('//')) return null;
  if (Array.isArray(party) && party.length === 2 && party[0] >= party[1]) return null;
  try {
    const base = new URL(url);
    const link = new URL(join, base);
    return base.protocol === 'https:' && link.protocol === 'https:' && link.origin === base.origin &&
      !link.username && !link.password && !base.username && !base.password ? link.href : null;
  } catch { return null; }
}

export class HubClient {
  constructor({ url = 'https://sevensevenseven.net', userAgent = '7cli/0.1', fetch: fetcher = globalThis.fetch } = {}) {
    this.url = url.replace(/\/$/, '');
    this.ua = userAgent;
    this.fetch = fetcher;
  }

  async post(path, body, token) {
    try {
      const r = await this.fetch(this.url + path, {
        method: 'POST',
        headers: {
          Accept: 'application/json',
          'Content-Type': 'application/json',
          'User-Agent': this.ua,
          ...(token ? { Authorization: `Bearer ${token}` } : {}),
        },
        body: JSON.stringify(body ?? {}),
        signal: AbortSignal.timeout(10_000),
      });
      const data = await r.json().catch(() => null);
      return { ok: r.ok, status: r.status, data };
    } catch {
      return { ok: false, status: 0, data: null };
    }
  }

  startLogin() { return this.post('/cli/start', {}); }
  pollLogin(code, secret) { return this.post('/cli/poll', { code, secret }); }
  getToken(cliToken, opts = {}) { return this.post('/cli/token', opts.silent ? { silent: true } : {}, cliToken); }
  ping(cliToken, opts = {}) { return this.post('/cli/ping', opts.idle ? { idle: true } : {}, cliToken); }
  setStatus(cliToken, status) { return this.post('/cli/status', { status }, cliToken); }
  leave(cliToken) { return this.post('/cli/leave', {}, cliToken); }
  logout(cliToken) { return this.post('/cli/logout', {}, cliToken); }
  react(cliToken, id, emoji, on) { return this.post('/cli/react', { id: String(id), emoji, on: !!on }, cliToken); }
  where(handles) { return this.post('/api/where', { handles }); }
}
