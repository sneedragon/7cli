// RChat: remilia.net's global chat through its public API (/api/v1), adapted from remilia-chat-kit for Node.
const POLL_MS = 4000, SLOW_MS = 30_000, FULL_MS = 30_000, PAGE = 50, SMALL = 20, KEEP = 300, MINE_MAX = 2000;

export const EMOJI = ['\u{1F639}', '\u{1F90D}', '\u{1F44D}', '\u{1F62E}', '\u{1F525}'];
export const COMMANDS = [
  ['/roll', 'a number from 1 to 100, or to the one you give'],
  ['/flip', 'heads or tails'],
  ['/shrug', '¯\\_(ツ)_/¯ after your text'],
];

export function command(text) {
  if (text.startsWith('//')) return text.slice(1);
  const m = /^\/(\w+)(?:\s+(.*))?$/s.exec(text.trim());
  if (!m) return null;
  const [, c, rest = ''] = m;
  if (c === 'roll') { const max = Math.min(1e6, Math.max(2, parseInt(rest, 10) || 100)); return `rolls ${1 + Math.floor(Math.random() * max)} (1-${max})`; }
  if (c === 'flip') return `flips a coin: ${Math.random() < 0.5 ? 'heads' : 'tails'}`;
  if (c === 'shrug') return `${rest ? rest + ' ' : ''}¯\\_(ツ)_/¯`;
  return null;
}

export const cmp = (a, b) => { a = String(a); b = String(b); return a.length - b.length || (a < b ? -1 : a > b ? 1 : 0); };

export function create(cfg) {
  const API = String(cfg.api || 'https://www.remilia.net/api/v1').replace(/\/$/, '');
  const UA = String(cfg.userAgent || '7cli/0.1');
  let keep = cfg.keep || KEEP;
  const fetcher = cfg.fetch || globalThis.fetch;
  const ears = {}, lines = new Map();
  let wait = cfg.poll || POLL_MS, timer = 0, cursor = null, more = false, first = true, busy = null, done = false, running = false, fullAt = 0;
  const emit = (ev, ...a) => { for (const f of ears[ev] || []) { try { f(...a); } catch (e) { console.error(e); } } };
  const store = cfg.storage || null;
  let refreshAfterWrite = false;

  let mine = new Set();
  try { mine = new Set(JSON.parse((store && store.getItem('rchat-mine')) || '[]')); } catch {}
  const saveMine = () => { try { store && store.setItem('rchat-mine', JSON.stringify([...mine].slice(-MINE_MAX))); } catch {} };
  const isMine = (id, e) => mine.has(`${id} ${e}`);

  async function call(method, path, body) {
    let previous;
    for (let tries = 0; tries < 2; tries++) {
      let r;
      try {
        const t = await cfg.token(tries > 0, previous);
        if (!t) { emit('signin'); return { ok: false, status: 401 }; }
        previous = t;
        r = await fetcher(API + path, {
          method,
          signal: AbortSignal.timeout(12_000),
          headers: {
            Accept: 'application/json',
            'User-Agent': UA,
            Authorization: 'Bearer ' + t,
            ...(body ? { 'Content-Type': 'application/json' } : {}),
          },
          ...(body ? { body: JSON.stringify(body) } : {}),
        });
      } catch { return { ok: false, status: 0 }; }
      const d = await r.json().catch(() => null);
      if (r.status === 401 && !tries) continue;
      if (r.status === 401) emit('signin');
      return { ok: r.ok, status: r.status, data: d && d.data !== undefined ? d.data : d };
    }
    return { ok: false, status: 401 };
  }

  function shape(m) {
    m = { ...m, id: String(m.id) };
    m.reactions = (Array.isArray(m.reactions) ? m.reactions : [])
      .filter((r) => typeof r?.emoji === 'string' && r.emoji && !/[\x00-\x1f\x7f-\x9f]/.test(r.emoji) && Number.isSafeInteger(r.count) && r.count > 0)
      .map((r) => ({ emoji: r.emoji, count: r.count, mine: r.is_reacted === undefined ? isMine(m.id, r.emoji) : !!r.is_reacted }));
    return m;
  }
  const same = (a, b) => a.text === b.text && a.edited_at === b.edited_at &&
    a.reply_to_id === b.reply_to_id && a.created_at === b.created_at &&
    JSON.stringify(a.author) === JSON.stringify(b.author) &&
    JSON.stringify(a.media) === JSON.stringify(b.media) &&
    JSON.stringify(a.reactions) === JSON.stringify(b.reactions);

  function take(got, older, livePage) {
    const fresh = [];
    const ids = new Set();
    let oldest;
    for (const raw of got) {
      const id = String(raw.id);
      if (ids.has(id)) continue;
      ids.add(id);
      if (oldest === undefined || cmp(id, oldest) < 0) oldest = id;
      const m = shape(raw), known = lines.get(id);
      if (known) { if (!same(known, m)) { lines.set(id, m); emit('change', m); } continue; }
      lines.set(id, m); fresh.push(m);
    }
    if (livePage) {
      for (const id of lines.keys()) {
        if (!ids.has(id) && !id.startsWith('-') && (oldest === undefined || cmp(id, oldest) >= 0)) {
          lines.delete(id);
          emit('remove', id);
        }
      }
    }
    fresh.sort((a, b) => cmp(a.id, b.id));
    if (fresh.length) emit('add', fresh, !!older, first);
    if (older) keep = Math.max(keep, lines.size);
    if (!older && lines.size > keep) {
      const all = [...lines.keys()].filter((id) => !id.startsWith('-')).sort(cmp);
      for (const id of all.slice(0, lines.size - keep)) { lines.delete(id); emit('drop', id); }
      cursor = all.at(-keep);
      more = !!cursor;
      emit('more', more);
    }
    return fresh.length;
  }

  async function pull(older) {
    if (busy) {
      if (!older) return busy;
      await busy;
    }
    if (done || busy || (older && !more)) return 0;
    busy = drain(older);
    return busy;
  }

  async function drain(older) {
    try {
      const added = await load(older);
      while (refreshAfterWrite && !done) {
        refreshAfterWrite = false;
        await load(false);
      }
      return added;
    } finally { busy = null; }
  }

  async function load(older) {
    const full = older || first || Date.now() - fullAt > FULL_MS;
    const got = [];
    let before = older ? cursor : null, page, gap;
    for (let i = 0; i < 4; i++) {
      const limit = full || before ? PAGE : SMALL;
      const r = await call('GET', `/global-chat/messages?limit=${limit}${before ? '&before=' + encodeURIComponent(before) : ''}`);
      if (done) return 0;
      if (!older) wait = r.status === 429 ? Math.min(SLOW_MS, wait * 2) : cfg.poll || POLL_MS;
      if (r.status === 429) { emit('status', 'Chat rate limited. Retrying shortly.'); return null; }
      if (!r.ok) { emit('status', r.status === 401 ? 'signin' : r.status ? `The chat did not load (${r.status}).` : 'The chat did not load, no connection.'); return null; }
      page = r.data;
      if (!Array.isArray(page?.messages)) { emit('status', 'Unexpected chat response. Retrying shortly.'); return null; }
      if (refreshAfterWrite && !older) return 0;
      const batch = page.messages.filter((m) => m?.id != null && String(m.id).length);
      if (page.messages.length && !batch.length) { emit('status', 'Invalid messages. Retrying shortly.'); return null; }
      got.push(...batch);
      gap = !older && !first && lines.size && got.length && !batch.some((m) => lines.has(String(m.id)));
      if (!gap || !page.has_more || !page.next_cursor || page.next_cursor === before) break;
      before = page.next_cursor;
    }
    if (gap) {
      for (const id of lines.keys()) emit('drop', id);
      lines.clear();
      if (page.has_more) emit('status', 'Catching up after a break. Use /older for earlier messages.');
    }
    emit('status', '');
    if (older || first || gap || (!got.length && page.has_more === false)) {
      cursor = page.next_cursor || null;
      more = !!page.has_more && !!cursor;
      emit('more', more);
    }
    if (full && !older) fullAt = Date.now();
    const added = take(got, older, !older && (got.length > 0 || page.has_more === false));
    first = false;
    return added;
  }

  function next() {
    clearTimeout(timer);
    if (done || !running) return;
    timer = setTimeout(async () => { await pull(false); next(); }, wait);
  }

  const api = {
    EMOJI, COMMANDS, command, call, cmp,
    on(ev, f) { (ears[ev] = ears[ev] || []).push(f); return api; },
    get: (id) => lines.get(String(id)) || null,
    all: () => [...lines.values()].sort((a, b) => (a.id.startsWith('-') ? 1 : 0) - (b.id.startsWith('-') ? 1 : 0) || cmp(a.id, b.id)),
    get more() { return more; },
    start() { if (done) return; running = true; void pull(false).then(next); return api; },
    pause() { running = false; clearTimeout(timer); },
    wake() { if (done) return; running = true; clearTimeout(timer); void pull(false).then(next); },
    stop() { done = true; running = false; clearTimeout(timer); },
    older() { return pull(true); },
    async send(text, replyTo) {
      const expanded = command(text);
      if (expanded === null && text.trimStart().startsWith('/')) {
        return { ok: false, error: 'Unknown or incomplete command. Try /help or use // for a literal slash.' };
      }
      const body = expanded ?? text;
      const r = await call('POST', '/global-chat/messages', { text: body, ...(replyTo ? { reply_to_id: String(replyTo) } : {}) });
      if (!r.ok) return r;
      // Only a page proves continuity. Inserting the receipt would hide gaps before it.
      if (busy) refreshAfterWrite = true;
      else void pull(false);
      return r;
    },
    async react(id, emoji, on) {
      const r = await call('POST', `/global-chat/messages/${encodeURIComponent(id)}/reactions`, { emoji, is_reacted: on });
      if (!r.ok) return r;
      if (busy) refreshAfterWrite = true;
      const k = `${id} ${emoji}`;
      mine.delete(k); if (on) mine.add(k); saveMine();
      const m = lines.get(String(id)), n = r.data?.count;
      if (m) {
        const list = m.reactions.filter((x) => x.emoji !== emoji);
        const count = Number.isSafeInteger(n) && n >= 0 ? n : Math.max(0, ((m.reactions.find((x) => x.emoji === emoji) || {}).count || 0) + (on ? 1 : -1));
        if (count > 0) list.push({ emoji, count, mine: on });
        list.sort((a, b) => EMOJI.indexOf(a.emoji) - EMOJI.indexOf(b.emoji));
        m.reactions = list; emit('change', m);
      }
      return r;
    },
    user: (handle) => call('GET', '/users/' + encodeURIComponent(handle)),
  };
  return api;
}

export const RChat = { create, command, cmp, EMOJI, COMMANDS };
