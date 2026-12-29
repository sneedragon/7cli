import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { formatAuthorLabel, formatTimestamp, NAME_FORMATS, TIME_FORMATS } from '../lib/format.mjs';

describe('format helpers', () => {
  it('exports supported format options', () => {
    assert.deepEqual(TIME_FORMATS, ['24h', 'sec', '12h', 'rel']);
    assert.deepEqual(NAME_FORMATS, ['handle', 'name', 'both']);
  });

  it('formats same-day timestamps in 24h, sec, 12h, and rel modes', () => {
    const now = new Date(2026, 11, 29, 15, 5, 30).getTime();
    const fiveMinAgo = new Date(2026, 11, 29, 15, 0, 9).getTime();
    assert.equal(formatTimestamp(fiveMinAgo, '24h', now), '15:00');
    assert.equal(formatTimestamp(fiveMinAgo, 'sec', now), '15:00:09');
    assert.equal(formatTimestamp(fiveMinAgo, '12h', now), '3:00pm');
    assert.equal(formatTimestamp(fiveMinAgo, 'rel', now), '5m');
    assert.equal(formatTimestamp(now + 1000, 'rel', now), 'now');
  });

  it('prefixes date on earlier days and years', () => {
    const now = new Date(2026, 11, 29, 15, 5, 0).getTime();
    const yesterday = new Date(2026, 11, 28, 9, 4, 0).getTime();
    const lastYear = new Date(2025, 0, 2, 14, 30, 0).getTime();
    assert.equal(formatTimestamp(yesterday, '24h', now), 'Dec 28 09:04');
    assert.equal(formatTimestamp(yesterday, 'rel', now), 'yesterday');
    assert.equal(formatTimestamp(lastYear, '24h', now), 'Jan 2 2025 14:30');
    assert.equal(formatTimestamp(lastYear, 'rel', now), 'Jan 2 2025');
  });

  it('formats author labels for handle, name, and both', () => {
    const a = { handle: 'alice', name: 'Alice Wonder' };
    assert.equal(formatAuthorLabel(a, 'handle'), '~alice');
    assert.equal(formatAuthorLabel(a, 'name'), 'Alice Wonder');
    assert.equal(formatAuthorLabel(a, 'both'), 'Alice Wonder (~alice)');
    assert.equal(formatAuthorLabel({ handle: 'alice', name: 'alice' }, 'both'), '~alice');
  });
});
