import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { iTerm2TransmitImage, supportsITerm2, supportsKitty } from '../lib/media.mjs';

describe('inline image terminal detection', () => {
  it('detects Kitty and iTerm2 environments without overriding NO_COLOR', () => {
    assert.equal(supportsKitty({ KITTY_WINDOW_ID: '1' }), true);
    assert.equal(supportsKitty({ TERM_PROGRAM: 'ghostty' }), true);
    assert.equal(supportsKitty({ KITTY_WINDOW_ID: '1', NO_COLOR: '1' }), false);

    assert.equal(supportsITerm2({ TERM_PROGRAM: 'iTerm.app' }), true);
    assert.equal(supportsITerm2({ LC_TERMINAL: 'iTerm2' }), true);
    assert.equal(supportsITerm2({ TERM_PROGRAM: 'WezTerm' }), true);
    assert.equal(supportsITerm2({ TERM_PROGRAM: 'iTerm.app', NO_COLOR: '1' }), false);
    assert.equal(supportsITerm2({ TERM: 'xterm-256color' }), false);
  });

  it('encodes iTerm2 OSC 1337 inline image sequences', () => {
    const buf = Buffer.from([0x89, 0x50, 0x4e, 0x47]);
    const seq = iTerm2TransmitImage(buf, 40);
    assert.ok(seq.startsWith('\x1b]1337;File=inline=1;size=4;width=40;preserveAspectRatio=1:'));
    assert.ok(seq.endsWith(`${buf.toString('base64')}\x07`));
  });
});
