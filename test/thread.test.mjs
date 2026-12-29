import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { buildThread } from '../lib/thread.mjs';

describe('buildThread', () => {
  const msgs = [
    { id: '1', reply_to_id: '0', text: 'root reply' },
    { id: '2', reply_to_id: '1', text: 'focus' },
    { id: '3', reply_to_id: '2', text: 'child a' },
    { id: '4', reply_to_id: '2', text: 'child b' },
    { id: '5', text: 'unrelated' },
  ];

  it('walks missing parent, ancestors root-first, focus, and sorted children', () => {
    const chain = buildThread(msgs, '2');
    assert.deepEqual(
      chain.map((x) => [x.kind, x.id || x.msg.id]),
      [
        ['missing', '0'],
        ['ancestor', '1'],
        ['focus', '2'],
        ['child', '3'],
        ['child', '4'],
      ],
    );
  });

  it('guards against cycles and returns empty for unknown ids', () => {
    assert.deepEqual(buildThread(msgs, '999'), []);
    const looped = [
      { id: '1', reply_to_id: '2', text: 'a' },
      { id: '2', reply_to_id: '1', text: 'b' },
    ];
    const chain = buildThread(looped, '2');
    assert.deepEqual(
      chain.map((x) => [x.kind, x.msg.id]),
      [
        ['ancestor', '1'],
        ['focus', '2'],
      ],
    );
  });
});
