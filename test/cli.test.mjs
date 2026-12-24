import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, it } from 'node:test';
import { HubClient, joinURL } from '../lib/hub.mjs';
import { RChat } from '../lib/rchat.mjs';
import { clearSession, loadSession, saveSession } from '../lib/session.mjs';
import { browserCommand, renderImage, shortMediaLabel, allowedMediaUrl, firstUrlIn, mediaOf } from '../lib/media.mjs';
import { avoidedStats, evaluate, exportFilters, importFilters, loadPrefs, noteAvoided, savePrefs } from '../lib/filter.mjs';
import { appendLog, checkUpdate, cmpSemver } from '../lib/extras.mjs';

it('offers Join only for available rooms on the game origin', () => {
  const url = 'https://game.test/lobby';
  assert.equal(joinURL({ url, join: '?room=4NHVM', party: [1, 2] }), url + '?room=4NHVM');
  assert.equal(joinURL({ url, join: 'https://game.test/a' }), 'https://game.test/a');
  assert.equal(joinURL({ url, join: '/a', party: [2, 2] }), null);
  for (const join of [undefined, '', '//bad.test', 'https://game.test.evil/', 'https://a@game.test',
    'http://game.test', 'https://game.test:8443', 'javascript:alert(1)', '/\x1b', '\\bad.test']) {
    assert.equal(joinURL({ url, join }), null);
  }
});

function listen(handler) {
  return new Promise((resolve) => {
    const s = createServer(handler);
    s.listen(0, '127.0.0.1', () => resolve({
      url: `http://127.0.0.1:${s.address().port}`,
      close: () => new Promise((r) => { s.closeAllConnections(); s.close(r); }),
    }));
  });
}

function readJson(req) {
  return new Promise((resolve) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      try { resolve(JSON.parse(Buffer.concat(chunks).toString('utf8'))); } catch { resolve({}); }
    });
  });
}

describe('7cli', () => {
  it('saves, loads, and clears session with 0600 permissions', () => {
    const dir = mkdtempSync(join(tmpdir(), '7cli-test-'));
    const file = join(dir, 'session.json');
    try {
      assert.equal(loadSession(file), null);
      saveSession({ cliToken: 'tok-123', handle: 'alice', name: 'Alice' }, file);
      assert.equal(statSync(file).mode & 0o777, 0o600);
      assert.deepEqual(loadSession(file), { cliToken: 'tok-123', handle: 'alice', name: 'Alice' });
      clearSession(file);
      assert.equal(loadSession(file), null);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  it('talks to hub /cli/* endpoints and /api/where, and drives RChat with User-Agent', async () => {
    const calls = [];
    const hubServer = await listen(async (req, res) => {
      const body = await readJson(req);
      calls.push({ url: req.url, auth: req.headers.authorization, ua: req.headers['user-agent'], body });
      res.setHeader('Content-Type', 'application/json');
      if (req.url === '/cli/start') return res.end(JSON.stringify({ code: 'ABCD-2345', secret: 'sec-1', url: 'http://hub/cli/auth?code=ABCD-2345', expiresIn: 300 }));
      if (req.url === '/cli/poll') return res.end(JSON.stringify({ status: 'ok', cliToken: 'sealed-1', handle: 'alice', name: 'Alice' }));
      if (req.url === '/cli/token') return res.end(JSON.stringify({ token: 'access-1', until: Date.now() + 300_000, handle: 'alice', name: 'Alice', cliToken: 'sealed-2' }));
      if (req.url === '/api/where') return res.end(JSON.stringify({ where: { alice: [{ id: '7cli', tag: '7CLI', name: '7CLI', colour: '#3f9c4b' }] } }));
      res.end(JSON.stringify({ ok: true }));
    });

    const chatCalls = [];
    const messages = [{ id: '100', text: 'hello world', created_at: Date.now(), author: { handle: 'bob', display_name: 'Bob' }, reactions: [] }];
    const chatServer = await listen(async (req, res) => {
      const body = req.method === 'POST' ? await readJson(req) : null;
      chatCalls.push({ method: req.method, url: req.url, ua: req.headers['user-agent'], auth: req.headers.authorization, body });
      res.setHeader('Content-Type', 'application/json');
      if (req.method === 'GET' && req.url.startsWith('/global-chat/messages')) {
        return res.end(JSON.stringify({ messages, has_more: false, next_cursor: null }));
      }
      if (req.method === 'POST' && req.url === '/global-chat/messages') {
        const msg = { id: '101', text: body.text, created_at: Date.now(), author: { handle: 'alice', display_name: 'Alice' }, reactions: [] };
        messages.push(msg);
        return res.end(JSON.stringify({ message: msg }));
      }
      res.statusCode = 404;
      res.end('{}');
    });

    try {
      const hub = new HubClient({ url: hubServer.url });
      const st = await hub.startLogin();
      assert.equal(st.data.code, 'ABCD-2345');
      const pol = await hub.pollLogin(st.data.code, st.data.secret);
      assert.equal(pol.data.cliToken, 'sealed-1');
      const tok = await hub.getToken(pol.data.cliToken);
      assert.equal(tok.data.token, 'access-1');
      assert.equal(tok.data.cliToken, 'sealed-2');
      const wh = await hub.where(['alice']);
      assert.equal(wh.data.where.alice[0].tag, '7CLI');

      const seen = [];
      const chat = RChat.create({
        api: chatServer.url,
        userAgent: '7cli/0.1',
        token: async () => tok.data.token,
        poll: 60_000,
      });
      chat.on('add', (lines) => seen.push(...lines));
      chat.start();
      await new Promise((r) => setTimeout(r, 80));
      assert.equal(seen.length, 1);
      assert.equal(seen[0].text, 'hello world');
      assert.equal(chatCalls[0].ua, '7cli/0.1');

      const sent = await chat.send('hi from 7cli');
      assert.equal(sent.ok, true);
      chat.stop();

      await hub.leave('sealed-2');
      assert.ok(calls.some((c) => c.url === '/cli/leave' && c.auth === 'Bearer sealed-2'));
    } finally {
      await hubServer.close();
      await chatServer.close();
    }
  });

  it('keeps slash mistakes local, supports literal slashes and recovers from failed auth', async () => {
    let attempts = 0;
    const posts = [];
    const chat = RChat.create({
      token: async () => { if (++attempts === 1) throw new Error('offline'); return 'ok'; },
      fetch: async (_, options) => {
        assert.ok(options.signal instanceof AbortSignal);
        posts.push(JSON.parse(options.body));
        return Response.json({});
      },
    });
    for (const line of ['/mut bob', '/mute', '/Logout', '/react', '/r', '/nonsense']) {
      assert.match((await chat.send(line)).error, /command/);
    }
    assert.equal(attempts, 0);
    assert.equal((await chat.send('test')).status, 0);
    chat.stop();
    assert.ok((await chat.send('//literal')).ok);
    assert.deepEqual(posts, [{ text: '/literal' }]);
  });

  it('refreshes after a send overlaps an older snapshot and keeps a bodyless reaction', async () => {
    let release;
    const pending = new Promise(resolve => { release = resolve; });
    let gets = 0;
    const chat = RChat.create({
      token: async () => 'token', poll: 60_000,
      fetch: async (_, options) => {
        if (options.method === 'POST') return new Response(null, { status: 204 });
        if (++gets === 1) await pending;
        return Response.json({ messages: gets === 1 ? [{ id: 1 }] : [{ id: 2 }, { id: 1 }] });
      },
    });
    try {
      chat.start();
      await chat.send('new');
      release();
      await chat.older();
      assert.equal(chat.get(2)?.id, '2');
      assert.equal(gets, 2);
      await chat.react('2', '🔥', true);
      assert.deepEqual(chat.get(2).reactions, [{ emoji: '🔥', count: 1, mine: true }]);
    } finally { chat.stop(); }
  });

  it('does not let a POST receipt hide intervening messages during catch-up', async () => {
    const range = (from, to) => Array.from({ length: to - from + 1 }, (_, i) => ({ id: to - i }));
    const pages = [range(51, 100), range(112, 131), range(62, 111)];
    const chat = RChat.create({
      token: async () => 'token', poll: 60_000,
      fetch: async (_, options) => {
        if (options.method === 'POST') return Response.json({ message: { id: 131 } });
        const messages = pages.shift();
        return Response.json({ messages, has_more: messages.length === 20, next_cursor: messages.at(-1).id });
      },
    });
    const seen = [];
    chat.on('add', batch => seen.push(...batch.map(m => Number(m.id))));
    try {
      chat.start();
      await chat.older();
      await chat.send('hi');
      await chat.older();
      assert.deepEqual(seen.slice(50), range(101, 131).reverse().map(m => m.id));
    } finally { chat.stop(); }
  });

  it('updates reply and media changes and forgets deleted messages at the live edge', async () => {
    const pages = [
      [{ id: 3 }, { id: 2, text: 'photo' }, { id: 1 }],
      [{ id: 2, text: 'photo', reply_to_id: 1, media: [{ url: '/photo.png' }] }, { id: 1 }],
      [],
    ];
    const chat = RChat.create({
      token: async () => 'token', poll: 60_000,
      fetch: async () => Response.json({ messages: pages.shift(), has_more: false }),
    });
    const removed = [];
    chat.on('remove', id => removed.push(id));
    try {
      chat.start();
      await chat.older();
      chat.wake();
      await chat.older();
      assert.equal(chat.get('2').media?.[0].url, '/photo.png');
      assert.equal(chat.get('2').reply_to_id, 1);
      assert.deepEqual(removed, ['3']);
      chat.wake();
      await chat.older();
      assert.deepEqual(chat.all(), []);
    } finally { chat.stop(); }
  });

  it('fills gaps in order and keeps explicitly loaded history through the next poll', async () => {
    const pages = [[2, 1], [6, 5], [4, 3], [2, 1], [0], [6, 5]];
    const cursors = [];
    const chat = RChat.create({
      keep: 6, token: async () => 'token', poll: 60_000,
      fetch: async url => {
        cursors.push(new URL(url).searchParams.get('before'));
        const ids = pages.shift();
        return Response.json({ messages: [null, ...ids.map(id => ({ id }))], has_more: ids.at(-1) > 0, next_cursor: ids.at(-1) });
      },
    });
    const seen = [];
    chat.on('add', messages => seen.push(...messages.map(m => m.id)));
    try {
      chat.start();
      await new Promise(resolve => chat.on('add', resolve));
      await new Promise(resolve => setImmediate(resolve));
      chat.wake();
      assert.equal(await chat.older(), 1);
      assert.deepEqual(seen, ['1', '2', '3', '4', '5', '6', '0']);
      chat.wake();
      await chat.older();
      assert.deepEqual(cursors, [null, null, '5', '3', '1', null]);
      assert.equal(chat.get(0).id, '0');
    } finally { chat.stop(); }
  });

  it('runs the terminal offline without posting typos, exposing mutes or signing in on 503', async () => {
    const dir = mkdtempSync(join(tmpdir(), '7cli-run-'));
    const session = join(dir, 'session.json'), prefs = join(dir, 'prefs.json');
    saveSession({ cliToken: 'saved', handle: 'alice' }, session);
    savePrefs({ ...loadPrefs(prefs), lastUpdateCheck: Date.now(), muted: { hidden: { mode: 'hide' } } }, prefs);
    const posts = [];
    let offline = true, signins = 0, child;
    const server = await listen(async (req, res) => {
      if (req.url === '/cli/start') { signins++; return res.end('{}'); }
      if (req.url === '/cli/token') {
        res.statusCode = offline ? 503 : 200;
        return res.end('{"token":"access"}');
      }
      if (req.url === '/api/where') {
        child.stdin.write('/r too soon\n');
        return; // Keep tags pending until teardown.
      }
      if (req.method === 'POST') { posts.push(await readJson(req)); return res.end('{}'); }
      res.end(JSON.stringify({ messages: [
        { id: 1, text: 'hello ' + 'x'.repeat(75), author: { handle: 'bob' } },
        { id: 2, text: 'secret', author: { handle: 'hidden' } },
        { id: 3, text: posts.length ? 'edited' : 'original', author: { handle: 'carol' } },
        { id: 4, text: 'one', author: { handle: 'bob' } },
        ...(posts.length ? [{ id: 5, text: 'two', author: { handle: 'bob' } }] : []),
      ] }));
    });
    const run = () => spawn(process.execPath, ['bin/7cli.mjs', '--no-presence', '--notify', '--log'], {
      env: { HOME: dir, SEVENCLI_SESSION: session, SEVENCLI_PREFS: prefs, HUB_URL: server.url, REMILIA_API: server.url },
      timeout: 5000,
    });
    try {
      const outage = run();
      assert.equal((await once(outage, 'close'))[0], 1);
      assert.equal(signins, 0);
      assert.equal(loadSession(session).cliToken, 'saved');
      offline = false;
      child = run();
      let output = '', sent = false;
      child.stdout.on('data', chunk => {
        output += chunk;
        if (!sent && output.includes('hello')) {
          sent = true;
          child.stdin.write('/mute-files bob on\n/export ~/copy.json\n/mute-files bob off\n/export ~/copy.json\n/mute-files unknown off\n');
          child.stdin.write('/find secret\n/mut bob\n/r ~bob\n/r hello back\n');
        }
      });
      const closed = once(child, 'close');
      for (let i = 0; !output.includes('two') && i < 100; i++) await new Promise(r => setTimeout(r, 20));
      child.stdin.end('/quit\n');
      assert.equal((await closed)[0], 0);
      assert.deepEqual(posts, [{ text: 'hello back', reply_to_id: '4' }]);
      const copy = loadPrefs(join(dir, 'copy.json'));
      const after = loadPrefs(prefs);
      const fileMute = evaluate(copy, { handle: 'bob', text: 'visible' });
      assert.ok(fileMute.hideFiles && !fileMute.filtered);
      assert.ok(!after.muted.bob && !after.muted.unknown && !after.notify && !after.log);
      assert.match(output, /#1 .*~bob: hello/);
      assert.match(output, /No message to reply to/);
      assert.match(output, /~carol: edited/);
      assert.match(output, /~bob: two/);
      assert.doesNotMatch(output, /~hidden/);
      assert.match(output, /Unknown or incomplete/);
      assert.ok(output.split('\n').filter(line => line.includes('xxx')).every(line => line.length <= 80));
    } finally {
      await server.close();
      rmSync(dir, { recursive: true, force: true });
    }
  });

  it('passes web links as one argument and strips control codes from labels', () => {
    const link = 'https://example.org/?one=1&two=2';
    assert.deepEqual(browserCommand(link, 'win32'), ['rundll32.exe', ['url.dll,FileProtocolHandler', link]]);
    assert.throws(() => browserCommand('file:///tmp/example'));
    assert.equal(shortMediaLabel('https://example.org/a%0Db%1B'), 'example.org/ab');
  });

  it('keeps a failed preview from ending chat', async () => {
    const result = await renderImage('https://cdn.remilia.net/example.png', {
      fetch: async () => { throw new Error('unavailable'); },
    });
    assert.deepEqual(result, { ok: false, error: 'image could not be loaded' });
  });

  it('extracts media URLs and enforces allowed hosts for inline image previews', () => {
    const items = mediaOf({ media: [{ kind: 'image', url: '/imgproxy/pic.png' }, { kind: 'video', url: 'https://cdn.remilia.net/v.mp4', thumbnail_url: '/t.jpg' }] });
    assert.equal(items.length, 2);
    assert.equal(items[0].url, 'https://www.remilia.net/imgproxy/pic.png');
    assert.equal(items[1].kind, 'video');
    assert.equal(firstUrlIn({ text: 'check https://sevensevenseven.net/p/7cli now', media: [] }), 'https://sevensevenseven.net/p/7cli');
    assert.equal(allowedMediaUrl('https://www.remilia.net/imgproxy/pic.png'), true);
    assert.equal(allowedMediaUrl('https://cdn.remilia.net/x.webp'), true);
    assert.equal(allowedMediaUrl('https://evil.example/track.png'), false);
    assert.equal(allowedMediaUrl('http://169.254.169.254/latest'), false);
  });

  it('filters muted users and keywords across all modes, tracks stats, and exports/imports', () => {
    const dir = mkdtempSync(join(tmpdir(), '7cli-prefs-'));
    const file = join(dir, 'prefs.json');
    try {
      const p = loadPrefs(file);
      p.muted.spammer = {};
      p.muted.bibleguy = { mode: 'bible', files: true };
      p.keywords.push({ word: 'coal', whole: true });

      assert.equal(evaluate(p, { handle: 'spammer', text: 'hi', id: '1' }).mode, 'soft');
      const bib = evaluate(p, { handle: 'bibleguy', text: 'noise', id: '2' });
      assert.equal(bib.mode, 'bible');
      assert.equal(bib.hideFiles, true);
      assert.ok(bib.verse && bib.verse.length === 2);
      assert.equal(evaluate(p, { handle: 'alice', text: 'pure coal here', id: '3' }).filtered, true);
      assert.equal(evaluate(p, { handle: 'alice', text: 'charcoal', id: '4' }).filtered, false);

      // Pause disables filtering but keeps permanent per-user file hide
      p.paused = true;
      assert.equal(evaluate(p, { handle: 'spammer', text: 'hi', id: '1' }).filtered, false);
      assert.equal(evaluate(p, { handle: 'bibleguy', text: 'hi', id: '2' }).hideFiles, true);

      noteAvoided(p);
      assert.equal(avoidedStats(p).total, 1);
      savePrefs(p, file);
      const reloaded = loadPrefs(file);
      assert.equal(reloaded.avoided.total, 1);

      const imported = loadPrefs(join(dir, 'other.json'));
      const res = importFilters(imported, exportFilters(reloaded));
      assert.equal(res.users, 2);
      assert.equal(res.keywords, 1);

      // filesOnly hides attachments without filtering text
      imported.muted.picguy = { files: true, filesOnly: true };
      const fg = evaluate(imported, { handle: 'picguy', text: 'nice pic', id: '5' });
      assert.equal(fg.filtered, false);
      assert.equal(fg.hideFiles, true);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  it('validates same-origin joinURLs, skips full rooms, and unescapes // literal slash', () => {
    assert.equal(joinURL({ url: 'https://game.example/', join: '?room=4NHVM', party: [2, 4] }), 'https://game.example/?room=4NHVM');
    assert.equal(joinURL({ url: 'https://game.example/', join: 'https://evil.example/?room=x' }), null);
    assert.equal(joinURL({ url: 'https://game.example/', join: '?room=FULL1', party: [4, 4] }), null);
    assert.equal(joinURL({ url: 'https://game.example/', join: '//evil.example/room' }), null);
    assert.equal(RChat.command('//hello'), '/hello');
    assert.equal(RChat.command('/unknown'), null);
  });

  it('restores filter settings and rejects invalid imports without partial changes', () => {
    const dir = mkdtempSync(join(tmpdir(), '7cli-import-'));
    try {
      const file = join(dir, 'prefs.json');
      const p = loadPrefs(file);
      importFilters(p, ['@Alice', '~constructor', '__proto__']);
      importFilters(p, { version: 1, mode: 'hide', hideFiles: true, alerts: ['Ping'], keywords: [{ word: 'foo', whole: true }] });
      const before = JSON.stringify(exportFilters(p));
      for (const bad of [{}, { users: [{ name: 'a' }] }, { muted: ['alice'] }, { muted: { bob: { files: 'yes' } } }, { users: ['bob'], keywords: [{ word: 4 }] }, { alerts: ['a\u001bb'] }]) {
        assert.throws(() => importFilters(p, bad));
        assert.equal(JSON.stringify(exportFilters(p)), before);
      }
      savePrefs(exportFilters(p), file);
      const restored = loadPrefs(file);
      assert.equal(JSON.stringify(exportFilters(restored)), before);
      assert.equal(evaluate(restored, { handle: 'alice', text: 'hi' }).mode, 'hide');
      writeFileSync(file, '{broken');
      assert.throws(() => loadPrefs(file), /Preserved/);
      assert.equal(readFileSync(file, 'utf8'), '{broken');
    } finally { rmSync(dir, { recursive: true, force: true }); }
  });

  it('compares semver, checks updates, and appends chat logs', async () => {
    assert.equal(cmpSemver('v0.3.0', '0.2.0') > 0, true);
    assert.equal(cmpSemver('v0.2.0', '0.2.0'), 0);
    const upd = await checkUpdate('0.2.0', {
      fetch: async () => ({ ok: true, json: async () => ({ tag_name: 'v0.3.0', html_url: 'https://github.com/sneedragon/7cli/releases/tag/v0.3.0' }) }),
    });
    assert.equal(upd.newer, true);
    assert.equal(upd.tag, 'v0.3.0');
    const dir = mkdtempSync(join(tmpdir(), '7cli-log-'));
    const f = join(dir, 'chat.log');
    try {
      appendLog(f, '2026-12-20T10:00:00Z ~alice: hi');
      assert.equal(statSync(f).mode & 0o777, 0o600);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});
