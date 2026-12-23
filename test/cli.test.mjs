import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { mkdtempSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, it } from 'node:test';
import { HubClient, joinURL } from '../lib/hub.mjs';
import { RChat } from '../lib/rchat.mjs';
import { clearSession, loadSession, saveSession } from '../lib/session.mjs';
import { allowedMediaUrl, firstUrlIn, mediaOf } from '../lib/media.mjs';
import { avoidedStats, evaluate, exportFilters, importFilters, loadPrefs, noteAvoided, savePrefs } from '../lib/filter.mjs';
import { appendLog, checkUpdate, cmpSemver } from '../lib/extras.mjs';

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

      const sent = await chat.send('hi from 7cli', null, { handle: 'alice' });
      assert.equal(sent.ok, true);
      chat.stop();

      await hub.leave('sealed-2');
      assert.ok(calls.some((c) => c.url === '/cli/leave' && c.auth === 'Bearer sealed-2'));
    } finally {
      await hubServer.close();
      await chatServer.close();
    }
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
