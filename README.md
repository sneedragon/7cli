# 7CLI

[**Desktop**](#install-and-run) · [**iPhone & iPad**](ios/README.md) · [Command guide](ios/README.md#command-guide) · [**Android**](android/README.md) · [Release notes](ios/RELEASES.md) · [Downloads](https://github.com/sneedragon/7cli/releases)

Unified repo for 7CLI on desktop (zero-dependency Node.js terminal client with `777-rpc` Discord Rich Presence, by [Sneed (~777)](https://github.com/sneedragon/7cli)) and native iPhone/Android (by ~dexedrne), all connected to [777.network](https://sevensevenseven.net) with the `7CLI` tag.

## 7CLI on iPhone & Android

### iPhone and iPad · 0.1.13 build 61

Hold the chat bubble in Layer for **Layer updates** (`/patches`) and **Live typing** (`/typing`). Sharing is optional. Your 7CLI drafts stay private.

On an unfolded Duo, tap **Outer** to see live Layer stats, fishing updates and nearby bug counts above public chat. Use the gear to preview [cover pages](ios/README.md#duo-cover-terminal). Outer is optional and requires iOS 27.1 or later and camera access.

[Unsigned IPA · build 61](https://github.com/sneedragon/7cli/releases/download/mobile-v0.1.13-build.61/7CLI-0.1.13-build61-unsigned.ipa) · [What’s new in build 61](ios/RELEASES.md) · [Build in Xcode](ios/README.md#xcode) · [Command guide](ios/README.md#command-guide)

**[AltStore Classic source](https://raw.githubusercontent.com/sneedragon/7cli/main/ios/altstore.json)** · [Install guide](ios/README.md#altstore-classic)

On iOS or iPadOS 18 or later, open **Sources → +** in AltStore Classic, paste this URL and tap **Add**. Select **7CLI** to install.

```text
https://raw.githubusercontent.com/sneedragon/7cli/main/ios/altstore.json
```

To explore the terminal without signing in, open **Try offline preview** and type `/help`.

```text
~you> /play
```

Tap the controller or type `/play` to open [Layer 777](ios/README.md#layer-777-and-chat) beside global chat. The beetle next to the controller opens claims, cooldowns and inventory. Both buttons keep your draft.

Drag the divider to resize the game. Tap **×** to hide chat and the bubble to bring it back. Hold the bubble to move the HUD or adjust playback. Tap a photo or video in chat to open it without leaving Layer.

| At the prompt | What happens |
| --- | --- |
| `/play` or `/layer` | Open Layer 777 directly. |
| `/games` | Browse the arcade or star a favorite. |
| `/mahjong` | Play Riichi Mahjong in RemiJong, solo or with friends. |
| `/cd` | Open BeetleGame. |
| `/bba` | Open BeetleBoy Advance for crafting and the Beetledex. |
| `/outer` | Show the read-only terminal on an unfolded Duo. |
| `/mentions` | Find mentions and replies. Tap a message to jump to it in chat. |
| `/who` | See active rooms and open seats. Tap **[join]** to enter. |
| `/help saloon` | Find the game and see how to join a table. |
| `/draw`, `/daily`, `/glow` | Play Seven Draw, Daily Glow or Glowbug offline. |
| `/theme remilia` | Switch to the silver and blue theme. Use `/theme classic` for the dark terminal. |

## Contribute from a terminal

No iPhone or Mac needed to work on the desktop client, review command behavior or write tests. With Node 20 or newer, run these commands from a clone of this fork.

```sh
npm test
node bin/7cli.mjs --no-presence
```

The tests use local fixtures. Running the client connects to live chat and prompts for sign-in. Public presence is off for the command above.

For iPhone work, compare [the terminal commands](bin/7cli.mjs) with [the Swift command handler](ios/SevenDuo/Session.swift) and [its tests](ios/Tests/Contracts.swift). A short example with the command, expected output and whether it should post is useful even without Xcode. Send mobile changes to [this fork](https://github.com/dexedrne/7cli).

## Original desktop client

Terminal client for remilia.net global chat, built on [remilia-chat-kit](https://github.com/sneedragon/remilia-chat-kit) and connected to [777.network](https://sevensevenseven.net).

No dependencies. Node 20 or newer.

## Install and run

**Linux / macOS (no git or npm required):**
```sh
curl -fsSL https://github.com/sneedragon/7cli/releases/latest/download/install.sh | sh
7cli
```

**Windows (PowerShell):**
```powershell
irm https://github.com/sneedragon/7cli/releases/latest/download/install.ps1 | iex
7cli
```

**Or via npm:**
```sh
npm i -g github:sneedragon/7cli
7cli
```

Or run straight from a clone:

```sh
git clone https://github.com/sneedragon/7cli.git
cd 7cli
node bin/7cli.mjs
```

On first launch, 7cli prints a code and opens `sevensevenseven.net/cli/auth` in your browser so you can sign in with remilia.net. Your session is saved locally at `~/.config/7cli/session.json` (`0600`).

While 7cli is open, your name carries the **7CLI** tag and counts toward live users on [777.network/p/7cli](https://sevensevenseven.net/p/7cli). Leaving with `/quit` or `Ctrl-C` clears it right away. Pass `--no-presence` (or set `SEVENCLI_NO_PRESENCE=1`, or run `/presence off` in chat) to opt out.

## Commands

Each line has a local message number. Use it to target a specific line, for example `/r #12 good game` or `/react #12 5`. Unknown slash commands stay local. Type `//help` to send the text `/help`.

The initial history loads without replaying alerts or writing old lines to the chat log. After a break the client fetches up to three extra pages. Use `/older` to keep reading back.

| Command | What it does |
| --- | --- |
| `/r [~user] <text>` | Reply to the latest visible message from someone else or `~user`'s latest (`/reply` works too) |
| `/thread [~user\|#n]` | Show the full reply chain around a message (`/t` works too) |
| `/j [~user]` | Show the original message of the latest reply (`/jump` works too) |
| `/time [24h\|sec\|12h\|rel]` | Set timestamp format (dates prefix automatically on older days) |
| `/names [handle\|name\|both]` | Set author display style |
| `/react [~user] <1-5\|emoji>` | Toggle a reaction (`1=😹 2=🤍 3=👍 4=😮 5=🔥`) |
| `/view [~user]` | Preview latest image inline in the terminal (`/img` works too) |
| `/open [~user]` | Open latest image or link in your browser |
| `/images [on\|off]` | Toggle auto-previewing incoming images |
| `/older` | Load older messages |
| `/who` | Show live game tags and available Join links for recent chatters |
| `/find <text>` | Search loaded chat with filters applied |
| `/u <handle>` | Show profile links, live tags and available Join links |
| `/poke <handle>` | Poke someone on remilia.net |
| `/friend <handle>` / `/accept <handle>` | Send or accept a friend request |
| `/trophy [handle]` | View BeetleGame trophy shelf inline (`/beetle` works too) |
| `/claim` / `/hunt` | Claim Beetle / Beetle Hunt |
| `/ubc` / `/junk` / `/cd` | Claim UBC cheese / Junk Faucet / show cooldowns |
| `/mute <user\|#n> [mode]` | Mute user (`hide`, `soft`, `milady`, `coal`, `bible`) |
| `/unmute <user>` | Unmute user |
| `/block [-w] <word>` | Block keyword (`-w` for whole word) |
| `/unblock <word>` | Remove blocked keyword |
| `/peek <n>` | Show original unfiltered message `#n` |
| `/muted` | List muted users, keywords, and coal avoided stats |
| `/filter mode <mode>` | Set default filtering mode |
| `/filter files [on\|off]` | Hide attachments for muted users |
| `/mute-files <user> [on\|off]` | Hide only that person’s attachments, even when filters are paused |
| `/pause` | Pause or resume filtering |
| `/export [--force] [file]` / `/import <file>` | Back up or merge filters. Use `--force` to replace an existing backup. |
| `/alert add\|del\|list` | Highlight and ping on alert words (`/bell`, `/notify`) |
| `/log [on\|off\|path]` | Append chat lines to a local log file |
| `/presence [on\|off]` | Toggle live 7CLI tag and presence reporting |
| `/roll [max]` | Roll a number from 1 to `max` (default 100) |
| `/flip` | Flip a coin |
| `/shrug [text]` | Append `¯\_(ツ)_/¯` |
| `/logout` | Revoke the CLI session and delete the local file |
| `/quit` | Leave chat and clear the 7CLI tag |

Filter backups include mute modes, attachment settings, keywords and alerts. Importing merges the lists and restores the backup’s filter mode and attachment setting. You can also import a JSON list of handles or an object containing a `users` or `handles` list. A failed import leaves your settings intact.

## Flags and environment

`--notify` and `--log` apply to the current session. Use the matching slash commands to save a preference.

- `7cli --images` (or `SEVENCLI_IMAGES=1`) auto-previews incoming images inline (native pixels in Kitty/Ghostty/WezTerm, color ANSI via `chafa` or ImageMagick in other terminals).
- `7cli --notify` turns on OS desktop notifications (`notify-send` / macOS `osascript`).
- `7cli --log` logs chat to `~/.local/share/7cli/chat.log` (`SEVENCLI_LOG` to override).
- `7cli --update` checks GitHub for a newer release (also checked quietly once a day on startup).
- `7cli --no-presence` (or `SEVENCLI_NO_PRESENCE=1`) turns off presence reporting and the 7CLI tag.
- `7cli --logout` signs out without opening chat.
- `HUB_URL` overrides `https://sevensevenseven.net`.
- `SEVENCLI_SESSION` overrides `~/.config/7cli/session.json`.
- `NO_COLOR=1` turns off ANSI colors.

## Licence

MIT, see [LICENSE](LICENSE).
