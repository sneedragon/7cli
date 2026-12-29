import { cmp } from './rchat.mjs';

export function buildThread(messages, focusId) {
  const list = Array.isArray(messages) ? messages : [];
  const byId = new Map();
  for (const m of list) {
    if (m && m.id != null) byId.set(String(m.id), m);
  }
  const key = String(focusId ?? '');
  const focus = byId.get(key);
  if (!focus) return [];

  const ancestors = [];
  const seen = new Set([key]);
  let cur = focus;
  let missingId = null;
  while (cur.reply_to_id != null && String(cur.reply_to_id) !== '') {
    const pid = String(cur.reply_to_id);
    if (seen.has(pid)) break;
    const parent = byId.get(pid);
    if (!parent) {
      missingId = pid;
      break;
    }
    seen.add(pid);
    ancestors.push(parent);
    cur = parent;
  }
  ancestors.reverse();

  const children = [];
  for (const m of byId.values()) {
    const id = String(m.id);
    if (m.reply_to_id != null && String(m.reply_to_id) === key && !seen.has(id)) {
      children.push(m);
    }
  }
  children.sort((a, b) => cmp(a.id, b.id));

  const out = [];
  if (missingId) out.push({ kind: 'missing', id: missingId });
  for (const m of ancestors) out.push({ kind: 'ancestor', msg: m });
  out.push({ kind: 'focus', msg: focus });
  for (const m of children) out.push({ kind: 'child', msg: m });
  return out;
}
