const EMOJI = ['\u{1F639}', '\u{1F90D}', '\u{1F44D}', '\u{1F62E}', '\u{1F525}'];

function jsonRes(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

export function createDemoEnv() {
  const now = Date.now();
  const min = 60_000;
  let nextId = 20;

  const users = new Map([
    ['demo', { handle: 'demo', display_name: 'Demo User', bio: 'Offline demo session for 7CLI.' }],
    ['milady', { handle: 'milady', display_name: 'Milady', bio: 'Testing reply chains and reactions.' }],
    ['beetle', { handle: 'beetle', display_name: 'Beetle Keeper', bio: 'Always hunting beetles.' }],
    ['pixel', { handle: 'pixel', display_name: 'Pixel', bio: 'Drawing in Seven Draw.' }],
  ]);

  const messages = [
    {
      id: '10',
      author: { handle: 'milady', display_name: 'Milady' },
      text: 'Welcome to 7CLI offline demo mode. No login or network required.',
      created_at: now - 14 * min,
      reactions: [{ emoji: EMOJI[4], count: 2, is_reacted: false }],
    },
    {
      id: '11',
      author: { handle: 'beetle', display_name: 'Beetle Keeper' },
      text: 'Try /thread #2 to inspect this whole reply chain.',
      created_at: now - 11 * min,
      reply_to_id: '10',
      reactions: [{ emoji: EMOJI[2], count: 1, is_reacted: true }],
    },
    {
      id: '12',
      author: { handle: 'pixel', display_name: 'Pixel' },
      text: 'And /react #2 5 toggles reactions against the in-memory API.',
      created_at: now - 9 * min,
      reply_to_id: '11',
      reactions: [],
    },
    {
      id: '13',
      author: { handle: 'milady', display_name: 'Milady' },
      text: 'Old edited message example.',
      created_at: now - 6 * min,
      edited_at: now - 2 * min,
      reactions: [{ emoji: EMOJI[0], count: 1, is_reacted: false }],
    },
    {
      id: '14',
      author: { handle: 'beetle', display_name: 'Beetle Keeper' },
      text: 'Switch clocks with /time 12h or /time rel, and names with /names both.',
      created_at: now - 2 * min,
      reply_to_id: '11',
      reactions: [],
    },
  ];

  const where = {
    milady: [{ id: 'layer777', tag: 'Layer', name: 'Layer 777', colour: '#7c6cf0', url: 'https://remilia.sevensevenseven.net', doing: 'Village Square' }],
    beetle: [{ id: '7cli', tag: '7CLI', name: '7CLI', colour: '#3f9c4b', url: 'https://sevensevenseven.net/p/7cli' }],
    pixel: [{ id: 'sevendraw', tag: 'Draw', name: 'Seven Draw', colour: '#d97706', url: 'https://sevensevenseven.net' }],
  };
  const statuses = { milady: 'online', beetle: 'away', pixel: 'online' };
  let demoStatus = 'online';

  const beetle = {
    xp: 420,
    level: 4,
    inventory: { horn_beetle: 2, junk_scrap: 5 },
    cooldowns: { catchBeetle: 0, beetleHunt: 0, claimUBC: 0, junkFaucet: 0 },
  };

  const session = { cliToken: 'demo-token', handle: 'demo', name: 'Demo User' };

  async function demoFetch(input, init = {}) {
    const url = new URL(String(input));
    const method = (init.method || 'GET').toUpperCase();
    const path = url.pathname;
    let body = {};
    if (init.body) {
      try { body = JSON.parse(String(init.body)); } catch {}
    }

    if (path === '/cli/token') return jsonRes({ token: 'demo-access', until: Date.now() + 3600_000, handle: 'demo', name: 'Demo User' });
    if (path === '/cli/ping') {
      const effective = body?.idle && demoStatus === 'online' ? 'away' : demoStatus;
      return jsonRes({ ok: true, manual: demoStatus, effective });
    }
    if (path === '/cli/status') {
      const next = typeof body?.status === 'string' ? body.status.trim().toLowerCase() : '';
      if (!['online', 'away', 'busy', 'invisible'].includes(next)) return jsonRes({ error: 'invalid status' }, 400);
      demoStatus = next;
      return jsonRes({ ok: true, manual: demoStatus, effective: demoStatus });
    }
    if (path === '/cli/leave' || path === '/cli/logout' || path === '/cli/react') return jsonRes({ ok: true });
    if (path === '/api/where') {
      const requested = Array.isArray(body.handles) ? body.handles : [];
      const out = {};
      const status = {};
      for (const h of requested) {
        const key = String(h).toLowerCase();
        if (where[key]) {
          out[key] = where[key];
          if (statuses[key]) status[key] = statuses[key];
        }
      }
      return jsonRes({ where: out, ...(Object.keys(status).length ? { status } : {}) });
    }

    const reactMatch = /^\/api\/v1\/global-chat\/messages\/(\d+)\/reactions$/.exec(path);
    if (method === 'POST' && reactMatch) {
      const id = reactMatch[1];
      const msg = messages.find((m) => m.id === id);
      if (!msg) return jsonRes({ error: { code: 'not_found', message: 'message not found' } }, 404);
      const emoji = String(body.emoji || '');
      const on = !!body.is_reacted;
      const list = Array.isArray(msg.reactions) ? msg.reactions : [];
      const existing = list.find((r) => r.emoji === emoji);
      let count = existing ? existing.count : 0;
      const wasOn = existing ? !!existing.is_reacted : false;
      if (on && !wasOn) count++;
      if (!on && wasOn) count = Math.max(0, count - 1);
      msg.reactions = list.filter((r) => r.emoji !== emoji);
      if (count > 0) msg.reactions.push({ emoji, count, is_reacted: on });
      return jsonRes({ data: { message_id: id, emoji, is_reacted: on, count } });
    }

    if (path === '/api/v1/global-chat/messages' && method === 'GET') {
      const before = url.searchParams.get('before');
      const limit = Math.min(100, Math.max(1, Number(url.searchParams.get('limit')) || 50));
      const pool = before ? messages.filter((m) => Number(m.id) < Number(before)) : messages;
      const slice = pool.slice(-limit);
      return jsonRes({ data: { messages: structuredClone(slice), has_more: pool.length > slice.length, next_cursor: slice[0]?.id || null } });
    }

    if (path === '/api/v1/global-chat/messages' && method === 'POST') {
      const text = String(body.text || '').trim();
      if (!text) return jsonRes({ error: { code: 'invalid_request', message: 'text required' } }, 400);
      const msg = {
        id: String(nextId++),
        author: { handle: 'demo', display_name: 'Demo User' },
        text,
        created_at: Date.now(),
        ...(body.reply_to_id ? { reply_to_id: String(body.reply_to_id) } : {}),
        reactions: [],
      };
      messages.push(msg);
      return jsonRes({ data: structuredClone(msg) }, 201);
    }

    if (path === '/api/v1/me' && method === 'GET') {
      return jsonRes({ user: { username: 'demo', displayName: 'Demo User', bio: 'Offline demo session.' }, isOwnProfile: true });
    }

    const userMatch = /^\/api\/v1\/users\/([^/]+)$/.exec(path);
    if (userMatch && method === 'GET') {
      const h = decodeURIComponent(userMatch[1]).toLowerCase();
      const u = users.get(h);
      if (!u) return jsonRes({ error: { code: 'user_not_found', message: 'not found' } }, 404);
      return jsonRes({ user: { username: u.handle, displayName: u.display_name, bio: u.bio }, isOwnProfile: h === 'demo' });
    }

    if (path === '/api/v1/me/beetle' && method === 'GET') return jsonRes({ data: structuredClone(beetle) });

    const beetleMatch = /^\/api\/v1\/me\/beetle\/actions\/([a-z-]+)$/.exec(path);
    if (beetleMatch && method === 'POST') {
      const action = beetleMatch[1];
      if (action === 'claim-cheese') return jsonRes({ data: { success: true, result: { cheese: 10, streak: 3 } } });
      beetle.inventory.junk_scrap = (beetle.inventory.junk_scrap || 0) + 1;
      return jsonRes({ data: { success: true } });
    }

    return jsonRes({ error: { code: 'not_found', message: path } }, 404);
  }

  return { session, fetch: demoFetch, messages };
}
