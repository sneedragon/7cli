import assert from 'node:assert/strict';
import net from 'node:net';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, it } from 'node:test';
import { DiscordIPC, buildActivity, encodeFrame, pickGame } from '../lib/discord-rpc.mjs';

describe('discord-rpc', () => {
  it('picks the first real game and ignores hub and 7cli', () => {
    assert.equal(pickGame([{ id: 'hub' }, { id: '7cli' }]), null);
    assert.equal(pickGame([{ id: '7cli' }, { id: 'layer777', name: 'Layer 777' }]).id, 'layer777');
  });

  it('builds a Discord activity with doing, party, since, and join/profile buttons', () => {
    const act = buildActivity('~Alice', {
      id: 'layer777',
      name: 'Layer 777',
      url: 'https://remilia.sevensevenseven.net/',
      join: 'https://remilia.sevensevenseven.net/?room=4NHVM',
      doing: 'Wave 7',
      party: [2, 4],
      since: 1_700_000_000_000,
    });
    assert.equal(act.details, 'Layer 777');
    assert.equal(act.state, 'Wave 7 (2/4)');
    assert.deepEqual(act.timestamps, { start: 1_700_000_000 });
    assert.deepEqual(act.buttons, [
      { label: 'Join game', url: 'https://remilia.sevensevenseven.net/?room=4NHVM' },
      { label: '777.network Profile', url: 'https://sevensevenseven.net/u/alice' },
    ]);
  });

  it('completes IPC handshake and sends SET_ACTIVITY over a local socket', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'rpc-test-'));
    const sockPath = join(dir, 'discord-ipc-0');
    const received = [];
    const srv = net.createServer((c) => {
      let buf = Buffer.alloc(0);
      c.on('data', (chunk) => {
        buf = Buffer.concat([buf, chunk]);
        while (buf.length >= 8) {
          const op = buf.readInt32LE(0);
          const len = buf.readInt32LE(4);
          if (buf.length < 8 + len) break;
          const msg = JSON.parse(buf.subarray(8, 8 + len).toString('utf8'));
          buf = buf.subarray(8 + len);
          received.push({ op, msg });
          if (op === 0) c.write(encodeFrame(1, { cmd: 'DISPATCH', evt: 'READY', data: { user: { username: 'sneed' } } }));
        }
      });
    });
    await new Promise((r) => srv.listen(sockPath, r));
    try {
      const ipc = new DiscordIPC({ clientId: '1234567890', socketPath: sockPath });
      assert.equal(await ipc.connect(), true);
      assert.equal(ipc.setActivity({ details: 'Layer 777', state: 'Fishing' }), true);
      await new Promise((r) => setTimeout(r, 30));
      assert.equal(received[0].op, 0);
      assert.equal(received[0].msg.client_id, '1234567890');
      assert.equal(received[1].op, 1);
      assert.equal(received[1].msg.cmd, 'SET_ACTIVITY');
      assert.equal(received[1].msg.args.activity.details, 'Layer 777');
      ipc.close();
    } finally {
      srv.close();
      rmSync(dir, { recursive: true, force: true });
    }
  });
});
