#!/usr/bin/env node
import { readFileSync } from 'node:fs';
import { DEFAULT_CLIENT_ID, DiscordBridge } from '../lib/discord-rpc.mjs';

const VERSION = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).version;

function argVal(args, flag) {
  const i = args.indexOf(flag);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : '';
}

function usage() {
  console.log([
    `777-rpc v${VERSION} — Discord Rich Presence bridge for 777.network`,
    '',
    'Usage: 777-rpc <remilia-handle> [--client-id <id>] [--interval <sec>] [--hub <url>] [--once] [--quiet]',
    '',
    'Options:',
    '  --client-id <id>   Discord Application ID (or set DISCORD_CLIENT_ID)',
    '  --interval <sec>   Poll interval in seconds (default: 20, min: 5)',
    '  --hub <url>        777.network origin (default: https://sevensevenseven.net)',
    '  --once             Fetch current activity, print JSON, and exit (dry run)',
    '  --quiet            Suppress status logs',
    '  --help             Show this help',
    '',
    'No sign-in needed. Reads your public live status from 777.network and updates',
    'your local Discord desktop app automatically while you play.',
  ].join('\n'));
}

async function main() {
  const args = process.argv.slice(2);
  if (!args.length || args.includes('-h') || args.includes('--help')) {
    usage();
    return;
  }

  const handleArg = argVal(args, '--handle') || args.find((a) => !a.startsWith('-')) || '';
  const handle = handleArg.replace(/^[~@]/, '').toLowerCase();
  if (!/^[a-z0-9_.-]{1,40}$/.test(handle)) {
    console.error('Please pass a valid remilia.net handle, e.g.: 777-rpc alice');
    process.exit(1);
  }

  const clientId = argVal(args, '--client-id') || process.env.DISCORD_CLIENT_ID || DEFAULT_CLIENT_ID;
  const hubUrl = argVal(args, '--hub') || process.env.HUB_URL || 'https://sevensevenseven.net';
  const sec = Number(argVal(args, '--interval') || 20);
  const intervalMs = Number.isFinite(sec) && sec >= 5 ? sec * 1000 : 20_000;
  const quiet = args.includes('--quiet');
  const once = args.includes('--once');

  const bridge = new DiscordBridge({
    handle,
    clientId,
    hubUrl,
    intervalMs,
    log: quiet ? () => {} : (m) => console.log(`[777-rpc] ${m}`),
  });

  if (once) {
    const act = await bridge.fetchActivity();
    console.log(JSON.stringify({ handle, activity: act ?? null }, null, 2));
    return;
  }

  if (!clientId) {
    console.error('Missing Discord Application ID. Pass --client-id <id> or set DISCORD_CLIENT_ID.');
    process.exit(1);
  }

  if (!quiet) console.log(`[777-rpc] Watching ~${handle} on ${hubUrl} (Ctrl-C to stop)`);
  bridge.start();

  const stop = () => { bridge.stop(); process.exit(0); };
  process.on('SIGINT', stop);
  process.on('SIGTERM', stop);
}

main().catch((e) => {
  console.error(e?.message || e);
  process.exit(1);
});
