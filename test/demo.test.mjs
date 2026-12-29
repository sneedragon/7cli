import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { createDemoEnv } from '../lib/demo.mjs';

describe('demo environment', () => {
  it('serves messages, posts, reactions, where tags, and beetle actions offline', async () => {
    const demo = createDemoEnv();
    const listRes = await demo.fetch('https://www.remilia.net/api/v1/global-chat/messages?limit=50');
    const listJson = await listRes.json();
    assert.equal(listRes.ok, true);
    assert.ok(listJson.data.messages.length >= 4);

    const postRes = await demo.fetch('https://www.remilia.net/api/v1/global-chat/messages', {
      method: 'POST',
      body: JSON.stringify({ text: 'demo hello', reply_to_id: '10' }),
    });
    const postJson = await postRes.json();
    assert.equal(postRes.status, 201);
    assert.equal(postJson.data.text, 'demo hello');

    const reactRes = await demo.fetch(`https://www.remilia.net/api/v1/global-chat/messages/${postJson.data.id}/reactions`, {
      method: 'POST',
      body: JSON.stringify({ emoji: '🔥', is_reacted: true }),
    });
    const reactJson = await reactRes.json();
    assert.equal(reactJson.data.count, 1);
    assert.equal(reactJson.data.is_reacted, true);

    const whereRes = await demo.fetch('https://sevensevenseven.net/api/where', {
      method: 'POST',
      body: JSON.stringify({ handles: ['milady', 'unknown'] }),
    });
    const whereJson = await whereRes.json();
    assert.equal(whereJson.where.milady[0].tag, 'Layer');
    assert.equal(whereJson.where.unknown, undefined);

    const meRes = await demo.fetch('https://www.remilia.net/api/v1/me');
    const meJson = await meRes.json();
    assert.equal(meJson.user.username, 'demo');
  });
});
