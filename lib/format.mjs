export const TIME_FORMATS = ['24h', 'sec', '12h', 'rel'];
export const NAME_FORMATS = ['handle', 'name', 'both'];

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function toMs(ts) {
  if (typeof ts === 'number') return ts < 1e12 ? ts * 1000 : ts;
  const parsed = Date.parse(ts);
  return Number.isNaN(parsed) ? 0 : parsed;
}

function sameCalendarDay(a, b) {
  return a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate();
}

function relativeTime(ms, now) {
  const diff = now - ms;
  if (diff < 1000) return 'now';
  if (diff < 60_000) return `${Math.floor(diff / 1000)}s`;
  if (diff < 3600_000) return `${Math.floor(diff / 60_000)}m`;
  if (diff < 86400_000) return `${Math.floor(diff / 3600_000)}h`;
  const d = new Date(ms);
  const n = new Date(now);
  const y = new Date(now);
  y.setDate(y.getDate() - 1);
  if (sameCalendarDay(d, y)) return 'yesterday';
  const md = `${MONTHS[d.getMonth()]} ${d.getDate()}`;
  return d.getFullYear() === n.getFullYear() ? md : `${md} ${d.getFullYear()}`;
}

export function formatTimestamp(ts, format = '24h', now = Date.now()) {
  const ms = toMs(ts);
  if (!ms) return '??:??';
  const d = new Date(ms);
  if (Number.isNaN(d.getTime())) return '??:??';
  if (format === 'rel') return relativeTime(ms, now);

  const hh = d.getHours();
  const mm = String(d.getMinutes()).padStart(2, '0');
  const ss = String(d.getSeconds()).padStart(2, '0');
  let clock;
  if (format === 'sec') {
    clock = `${String(hh).padStart(2, '0')}:${mm}:${ss}`;
  } else if (format === '12h') {
    const h12 = hh % 12 || 12;
    clock = `${h12}:${mm}${hh < 12 ? 'am' : 'pm'}`;
  } else {
    clock = `${String(hh).padStart(2, '0')}:${mm}`;
  }

  const n = new Date(now);
  if (sameCalendarDay(d, n)) return clock;
  const md = `${MONTHS[d.getMonth()]} ${d.getDate()}`;
  return d.getFullYear() === n.getFullYear() ? `${md} ${clock}` : `${md} ${d.getFullYear()} ${clock}`;
}

export function formatAuthorLabel(author, style = 'handle') {
  const handle = String(author?.handle || '').trim();
  const name = String(author?.name || author?.display_name || author?.displayName || '').trim();
  if (style === 'name') return name || (handle ? `~${handle}` : '~unknown');
  if (style === 'both') {
    if (name && handle && name.toLowerCase() !== handle.toLowerCase()) {
      return `${name} (~${handle})`;
    }
    return handle ? `~${handle}` : name || '~unknown';
  }
  return handle ? `~${handle}` : name || '~unknown';
}
