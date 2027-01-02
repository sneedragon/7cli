# 7CLI on iPhone and iPad

The SwiftUI client for [Sneed’s 7CLI](https://sevensevenseven.net/p/7cli), part of the [7CLI repository](../README.md). Chat on [RemiliaNET](https://www.remilia.net/) and play Layer 777 on the same screen.

[Unsigned IPA · build 61](https://github.com/sneedragon/7cli/releases/download/mobile-v0.1.13-build.61/7CLI-0.1.13-build61-unsigned.ipa) · [What’s new in build 61](RELEASES.md) · [Layer controls](#layer-777-and-chat) · [Command guide](#command-guide) · [MIT license](../LICENSE)

<p>
  <img src="screens/small.png" width="26%" alt="Compact chat on a phone">
  <img src="screens/flat.png" width="33%" alt="Wide terminal with a row of slash commands">
  <img src="screens/flex.png" width="33%" alt="Flex mode with a terminal keyboard below the fold">
</p>

These simulator previews use fictional chat and fixed viewport sizes. Tap **Try offline preview** to explore the same sample conversation. The preview never connects to chat or sends anything.

## Install

Install build 61 with AltStore Classic or sign the unsigned IPA yourself.

### AltStore Classic

On iOS or iPadOS 18 or later, open **Sources** in [AltStore Classic](https://altstore.io/), tap **+** and paste this source URL.

```text
https://raw.githubusercontent.com/sneedragon/7cli/main/ios/altstore.json
```

Review the source, tap **Add**, then select **7CLI** to install. Keep the source added to see future releases.

### Xcode

Open [SevenDuo.xcodeproj](SevenDuo.xcodeproj) in Xcode 27.2 or later. Choose the SevenDuo scheme and an iPhone or iPad simulator, then run. For your own iPhone or iPad, select your development team under Signing & Capabilities and choose the device. Use a unique bundle identifier if Xcode asks for one. The deployment target is iOS 18. Native fold detection needs iOS 27.1 or newer.

Check [7CLI releases](https://github.com/sneedragon/7cli/releases) for downloads. [Earlier mobile previews](https://github.com/dexedrne/7cli/releases) through 0.1.10 are still available. An unsigned IPA requires your own signing.

The app uses the 777 browser approval flow. Check the displayed code before approving. Sign-in is stored in the device’s Keychain, independent of the desktop client.

## Fold the phone

| Position | Behavior |
| --- | --- |
| Closed | The cover screen shows a single terminal and prompt. Tap the prompt for commands. |
| Flat | Auto keeps chat full width in both landscape and portrait. Choose Book manually if you want the speaker list beside it. |
| Flex | Chat stays above the horizontal fold. The lower pane has shortcuts and a touch keyboard with slash and tilde keys. Tap the text field for the system keyboard. |
| Book | Chat runs on the left. Recent speakers, reactions and the prompt run on the right. |

<img src="screens/book.png" width="80%" alt="Book layout with speakers, reactions and command prompt on the right">

<img src="screens/landscape.png" width="100%" alt="Unfolded landscape terminal with a reply selected">

On the Duo, message times use the space beneath the system status area. Hold a line for its time when the clock or camera is in the way. If there’s too little space for every shortcut, the ellipsis at the end of the command row shows the rest.

Tap the **keyboard-down** button beside Send to hide the keyboard without sending your draft. In Flex, the keyboard button also hides and restores the touch keypad.

**… → Layout** lets you try a split on a flat display. A real fold takes priority. Auto uses SwiftUI’s active division region, including its position and width. Book needs space for two columns. A narrow window falls back to the compact terminal. If the system keyboard covers the lower pane, the prompt moves beside the visible chat. Your draft and reply target stay in memory as the layout changes.

## Appearance

Classic is the default dark terminal. Use `/theme remilia` for silver panels, cobalt prompts and a starry title bar. Enter `/theme` to compare Classic, Remilia, Sakura, Amber, Ice and OLED. Switch directly with `/theme amber` or another theme name. Choose compact, standard or large chat text and toggle timestamps. Settings stay on this device.

<img src="screens/remilia-chat.png" width="100%" alt="Remilia theme with a silver chat window and cobalt prompt on an unfolded Duo">

## Arcade

[After Hours · 0.1.6 release notes](https://github.com/dexedrne/7cli/releases/tag/mobile-v0.1.6)

<p>
  <img src="screens/arcade.png" width="32%" alt="OLED arcade with three offline games and web game stars">
  <img src="screens/draw.png" width="32%" alt="A four of clubs in Seven Draw">
  <img src="screens/daily.png" width="32%" alt="A Daily Glow puzzle with five lights to collect">
</p>

Enter `/games` to browse the arcade. The controller opens Layer 777 directly when signed in and the arcade in offline preview. Both toolbar game buttons keep your unfinished reply in chat.

- `/draw` opens Seven Draw. Guess whether the next card will be higher or lower. Aces are high. Ties cost nothing. Get seven hits before your second miss. Leaving ends the hand. Wins stay on the device.
- `/glow` opens Glowbug, a solo puzzle you can also play from the BeetleGame cooldown panel or offline preview. Swipe or tap an arrow to slide until you hit a wall. Pick up every light. Par is the fewest moves possible. Hint highlights the first move of a shortest route from your current position. Tap the board number to switch puzzles or see your best scores.
- `/daily` or `/play daily` opens Daily Glow. A new rotation or reflection of a Glowbug puzzle is available each day at 00:00 UTC. Finish on consecutive days to build your streak. Replaying improves your best without adding an extra day. Daily progress is saved separately from the regular boards.

### Duo cover terminal

On an unfolded iPhone Duo with iOS 27.1 or later, tap **Outer** beside the beetle and confirm camera access. Tap it again to stop. In Layer, hold the chat bubble and choose **Turn on Outer** or **Turn off Outer**. Narrow chat panes put the same switch under **…**.

Tap the gear beside **Outer**, open **… → Outer settings**, or hold the Layer bubble and choose **Outer settings**. Selecting a page previews it inside, even with the camera off. Tap **Enable camera and cover** to start. Anyone facing you can read the cover.

While playing Layer, hold the chat bubble and choose **Outer settings → Layer → Show Layer on cover**. For chat and stats together, choose **Auto**. The live strip shows your level and XP above public chat. A Golden Beetle countdown takes the place of the online count during an event. Choose **Chat** to hide the strip.

**Fishing on Auto and Layer.** The cover follows the visible spin rod, fight and catch indicators. Watch for lure depth, high tension, catch weight and rare morphs. Open **Record Board → Derby** for progress toward the last milestone and a reward reminder. Claim rewards inside Layer.

Open **Album → Tide Pools** in English to start an estimated tide countdown. You can close the Album and keep fishing. Open the tab again after the tide changes or after leaving the app. The timer uses the rounded minutes shown in Layer.

The Layer page shows your profile photo and handle above your live level, XP bar, online count and active play time. **777 totals** shows public counts for quests, beetles caught, fish and badges. These refresh every two minutes and may trail the game. When the Golden Beetle timer appears in the game, the cover shows how long until it lands or how long is left to catch it.

Layer and Auto read visible numbers from the in-game status bar and event timer once a second while selected or previewed in the foreground. Both leave out currency, location and inventory. Only Auto includes public chat alongside Layer stats. If the page says **Waiting for Layer**, open Layer inside 7CLI. Show the in-game status bar to bring back hidden level and XP fields.

Use **More** for Play, Who, Beetle and Clock. For chat and BeetleGame together, try **More → Play** with **Compact chat**. Messages stay above a two-by-two grid of Beetle timers. **Cover theme** can match the app or use its own colors. These appearance settings apply immediately and stay on this device. XP bar and chat animations follow Reduce Motion.

| Command | What appears outside |
| --- | --- |
| `/outer auto` or `/outer` | Your photo and handle, switching to live stats above public chat during Layer and timers during BeetleGame |
| `/outer layer` | Your public player card, live Layer status and Golden Beetle countdown. Open the game inside 7CLI with `/layer`. |
| `/outer play` | Public chat and four Beetle timers together. Use `/cd` inside to refresh. |
| `/outer chat` | Recent global lines, profile photos and reaction counts with your mutes applied |
| `/outer who` | Up to six recent speakers sharing activity on 777, with game tags and open seats. Joinable games come first. Muted speakers and invite links stay off the cover. |
| `/outer beetle` | Level, XP, shelf count and four cooldowns. Use `/cd` inside to refresh. |
| `/outer profile` | Your public Remilia photo and handle. If the photo is unavailable, only your handle appears. |
| `/outer clock` | Local date and 24-hour time with a minute scale. No handles or chat. |
| `/outer off` | Stop the camera and clear the cover |

Profile and Layer use your public 777 player page. Chat, Play and Who show Remilia profile photos next to speakers, with a colored initial if a photo is missing. Muted speakers stay hidden. Photo requests use public Remilia and 777 URLs without login credentials. Photos are cached in memory and cleared on sign-out. Offline preview skips these requests.

The cover starts off. When you enable it, iOS uses the rear camera and shows its camera indicator. The camera feed is never displayed. Tap **Outer** to stop. Folding or leaving the foreground pauses the camera. Returning unfolded resumes it. Signing out or restarting resets the mode to off.

The outside terminal is read-only. It has no draft, sign-in prompt, private inventory or send button. 7CLI doesn't record or upload camera images. To try it without signing in, use **Try offline preview**, then **Outer settings → Chat**. Open `/cd` for sample timers.

### Layer 777 and chat

Hold the chat bubble or open **…** for **Layer updates** (`/patches`) and **Live typing** (`/typing`). Check the latest five patches and player count from 777. Choose **Reload Layer** and confirm to reconnect to the world.

Use **Live typing** to open Layer’s Chat settings. If you enable **Live typing on the fan hub**, people on 777 and in other games can see what you type in Layer’s global chat before you send it. Your 7CLI drafts stay private.

<img src="screens/layer-split.png" width="100%" alt="Layer 777 sign-in on the left and the global chat prompt on the right">

*Simulator preview at the unfolded landscape size with sample chat.*

Tap the controller or type `/play` or `/layer` to play [Layer 777](https://remilia.sevensevenseven.net/). On the unfolded Duo, try **… → Game first · 75%**. The divider stops early on smaller screens to leave room to type. Use **Swap sides** to put the game under your preferred hand.

| In the game | What to do |
| --- | --- |
| Resize | Drag anywhere along the divider or double-tap it to reset. VoiceOver users can swipe up or down on “Layer 777 size”. |
| Stack | Pick **Flex split** or **Side by side**. A physical hinge sets the split when bent. |
| Move and use tools | Turn on **… → Gamepad**. Hold an arrow or slide between two arrows for a diagonal. Move to the center or lift your thumb to stop. Hold **[use]** for tools. Tap **[bag]** or **[map]** for gear or directions. |
| Check battery and heat | When chat is hidden, the draggable chat bubble shows battery percentage, a charging bolt and the iOS heat level (OK, WARM, HOT or CRIT) below the unread count. Hide this line in **… → Play settings → Battery & heat**. |
| Adjust music | In Layer’s settings, raise **Music** for the radio, Cyberia and screens. **Effects volume** is separate. Map radios fade with distance. |
| Keep playing during alerts | Turn on **… → Play settings → Mix with alerts** to let Layer share audio with notifications and other apps. |
| Switch apps during a song | Enable **… → Play settings → Background audio** for players that support it. This can play through Silent Mode. Layer's own volume, distance and provider restrictions still apply. Embedded YouTube tracks cannot play in the background. |
| Float chat | Choose **Chat overlay** for a translucent, scrollable terminal over the game. **Show split** brings back both panes on wide screens. |
| Retry silent radio | Open **Now** in the MP3 player and make sure the speaker is on. Hold the 7CLI bubble and choose **Retry radio**. If the player disappeared, 7CLI can refresh the selected channel and use Layer’s **Tap to start audio** button. A recent YouTube error number may appear even after the player closes. |
| Watch a clip | Tap a photo or video in 7CLI to open it over chat. The arrows expand it on a flat screen. **×** returns to chat and leaves Layer running. |
| Hide chat | Tap **×** to return controller input to Layer and collapse chat to the unread bubble. Drag it to move it, tap to open the overlay, or hold for controls. The cover screen starts with the bubble. |
| Find mentions | Tap **[@1]** to read mentions and replies. Opening the list clears the Layer badge. Turn the light tap off in **Play settings → Mention haptics**. |
| Send a quick reply | **↵ buttons send immediately to global chat**, including the selected reply target. Your draft stays put. Tap the pencil to edit up to eight buttons. |
| Type | Sending a message hides the keyboard once the draft is empty. The keyboard-down button hides it without sending. The game keeps its size. |
| Check BeetleGame | The timer shows the next cooldown and the number ready. Tap it to open BeetleGame. Turn the timer off in **Play settings**. |
| Take a screenshot | Choose **Screenshot mode** to hide the terminal and app controls. Take a screenshot, tap anywhere or wait 15 seconds to restore them. Layer’s own interface stays visible. |

Hold the unread bubble or open **…** in chat and choose **Layer controls**. The arrow moves the panel between the top and bottom. **×** closes the panel without leaving the game.

- **Play** uses Layer’s own settings. **UI %** and **Settings → Look → UI size** share one value across all layouts. **Zoom %** adjusts the camera separately. If those controls are unavailable, finish joining Layer and tap retry. Mini chat briefly shows up to three new messages while chat is collapsed. It respects your mute list and lets taps through. Controller mode hides the virtual stick and tablet touch buttons while an extended gamepad is connected.
- **Move HUD** is also in the bubble and chat menus. Drag the outlined groups, or tap **Groups → Buttons** to move individual keys and hotbar slots. For a hard-to-reach handle, choose **Status** (top left), **World** (top right), **Hotbar** or another name from that menu, then tap its destination. Tap **Done** to save for this layout. The arrow moves the toolbar out of your way. **Cancel** discards the changes. On narrow panes, you can also move the whole top row or the vertical side bar when shown. Alerts have a handle even when empty. Touch buttons appear when available. Moving the joystick also moves its touch area. Hidden actions appear in the editor only while available in Layer.
- **HUD** moves the hotbar, notifications and top status row. Moved controls stay in the play area when Layer’s chat is docked. Layer handles its own window gestures. **Reset HUD** restores this layout’s positions and leaves Layer’s UI size alone.
- **Stats** shows foreground playtime, battery change since opening Layer, iOS heat level and the latest chat request time. **Auto** reduces visual effects when iOS reports serious or critical heat. **Low** keeps them reduced. **Full** leaves the effects alone.

The phone remembers the chat mode, side and bubble position separately for the cover, unfolded screen, manual Flex, and horizontal and vertical folds. **Play settings → Reset layout** resets the current view.

The optional gamepad sits above the chat prompt. It hides when you type, collapse chat or make the pane too small. Hide the keyboard and enlarge chat to bring it back. On a short pane it takes the place of the quick replies and cooldown line. Layer’s regular tap controls still work. The pad sends the arrow keys and Layer’s default E, B and M shortcuts. If you changed those bindings in Layer, the buttons follow your new assignments.

- To leave the game, choose **… → Close Layer 777** or hold the bubble and choose **Close Layer 777**, then confirm. Your draft and selected reply stay in the terminal.
- Sign in to Layer with RemiliaNET once. You can close the game or quit 7CLI and return while the game session remains valid. Layer keeps its own website data on this phone, separate from Safari. Signing out of 7CLI or letting your 7CLI login expire clears that data. Layer may also ask you to sign in again when its session expires.
- `/play layer`, `/layer777` and `/play layer777` open the same view.

Quick replies are saved on this phone and shared across accounts. Use one line per button, up to 60 characters. Slash commands are disabled here.

### 777 games

The web section of `/games` features games from [777](https://sevensevenseven.net/). Star one to pin it at the top. Layer opens beside chat. The others open in Safari inside 7CLI.

| Game | Command | Room code |
| --- | --- | --- |
| Layer 777 | `/play layer` | |
| RemiJong (Riichi Mahjong) | `/mahjong`, `/remijong` or `/play mahjong` | |
| ToyBox | `/play toybox` | |
| RemiPaint | `/play remipaint` | |
| Beetlemon | `/play beetlemon` | |
| MiladyKart | `/play miladykart` | |
| SALOON | `/play saloon` | Yes |
| SPIDERTAG | `/play spidertag` | Yes |
| RadZombies | `/play radzombies` | Yes |
| RadPayne | `/play radpayne` | |
| RADTAP | `/play radtap` | |
| SHITBOX | `/play shitbox` | |

For a room, add the five-character code after the game name, as in `/play saloon 4NHVM`. Use your friend's actual code. The command opens the game's invite URL without posting to chat. Availability depends on the host.

Glowbug saves your current board and personal bests on this device across accounts. Switching boards starts the selected board over. No moves or scores go to chat, 777 or BeetleGame. Web games handle their own sign-in and saves. 7CLI never appends a chat token or handle to a game link.

## BeetleGame

Tap the beetle next to the controller and choose **BeetleBoy Advance**, or enter `/bba`. You can also use `/beetleboy` or `/play bba`. Browse recipes, craft and check the Beetledex in [Sneed’s hosted game](https://remilia.sevensevenseven.net/beetle/). **Done** returns to the screen you came from. The native panel refreshes your cooldowns and inventory when you return to it.

BeetleBoy Advance shares Layer’s website data for this 7CLI account. If prompted, sign in on RemiliaNET. Signing out of 7CLI clears the shared game session. [BeetleBoy Advance on GitHub](https://github.com/sneedragon/beetleboy-advance)

Tap the beetle next to the controller at the top right or type `/cd` to see your level, XP, beetle count, inventory and live cooldown timers. Tap a ready action to run it once. Type a command and press Send for the same action. Game commands stay out of global chat. The offline preview uses sample numbers and disables actions.

| Command | What it does |
| --- | --- |
| `/claim` | Catch a beetle |
| `/hunt` | Run a Beetle Hunt and show what changed in your inventory |
| `/ubc` or `/cheese` | Claim UBC cheese and show your streak when available |
| `/junk` or `/faucet` | Use the Junk Faucet |
| `/cd` or `/cooldowns` | Refresh cooldowns |
| `/inv` or `/inventory` | Open the panel with your inventory below the timers |
| `/trophy [~user]` or `/beetle [~user]` | Show a trophy shelf. Leave out the handle for your own shelf. |

Hold a chat line and choose **Trophy shelf** to see that speaker’s shelf. If the preview is blocked, try the browser link. If your account lacks BeetleGame permission, sign out and sign back in to request access. After a connection failure, refresh the panel before trying an action again.

## Command guide

<img src="screens/guide.png" width="100%" alt="Unfolded 7CLI guide with the optional Remilia theme and a local coin flip preview">

Tap your handle, choose **… → Command guide**, or send `/help` to open the guide on your phone. Search by command, game, emoji or topic. Try `/help dice`, `/help saloon` or `/help cheese`. This search stays separate from your chat search.

On a wide display, select a command from the index to see the details beside it. Try `/help flip` or `/help dice` for a local preview. The preview stays on your phone. Sending the command draws a fresh result.

**Open** takes you to a screen. **Insert** prepares the command. Edit the prompt and press Send to run it. Tapping a row never posts to chat or claims a reward.

### What everyone sees

| You type | Example result in global chat |
| --- | --- |
| `/flip` | `flips a coin: heads` or `flips a coin: tails` |
| `/roll 6` | `rolls 4 (1-6)` |
| `/shrug gg` | `gg ¯\_(ツ)_/¯` |
| `//help` | `/help` as a normal message |

The phone generates the coin toss and dice roll. Each side of the coin has a 50% chance. A plain `/roll` uses 1–100. The maximum is limited to 2–1,000,000.

### Who’s playing

Open `/who` or the Book speaker list. Games with an open invite come first. Pull down to refresh, tap a handle to reply or tap **[join]** to open the room. You can also hold a chat message to join.

```text
~canal
[SALOON] At the table     [join]
3/6 · 3 open · 12m

~cobalt
[RADZ] Wave 20
2/2 · full · 1h
```

Activity, seats and elapsed time appear when the game shares them. The timer starts at one minute. Full rooms and expired invites have no Join button. Only HTTPS invites on the game’s own host can open. The offline preview shows sample activity with no live links.

### Chat shortcuts

Tap the magnifying glass or the `/find` shortcut to search by text or handle without changing your draft. Hold a match and choose **Show in chat** to read it in context. Use **Search older** to include an earlier page. While you read older messages, the down arrow counts new lines that match your search and mutes.

Tap a message to select it, or swipe right on its text to start typing a reply. Hold to copy, react or mute the sender. The ellipsis menu also controls layout, public presence and sign-out.

Tap an attachment or a direct photo or video link to view it in chat. Pinch or double-tap photos to zoom. Video starts on tap. Protected clips download before playback and the temporary file is removed when you close the viewer. Only RemiliaNET media loads previews automatically. Standalone Remilia post links show the post number. Hold the message and choose **Copy** for the full URL.

Drag one screenshot from its iPhone thumbnail or Photos onto chat. If chat is collapsed over Layer, drop it on the chat bubble. Add an optional caption beside the thumbnail and tap **↑** to send. The screenshot stays on your device until you tap the arrow.

You can also tap **photo +** beside the message field. Use the account icon to check your RemiliaNET web account or sign in if needed. Choose the photo icon or tap **Stickers** and use the emoji keyboard in the sticker field. You can also paste an image there. Stickers send as still images.

Photos go to Global Chat through the RemiliaNET web account signed in on this device. Use the account icon to check it before sending. **×** cancels the photo and restores your CLI draft and reply. If 7CLI can’t confirm a send, check Global Chat before trying again.

The native picker shares only the selected image. 7CLI renders a still copy without the original filename or location metadata. Saving a gallery image to Photos uses a separate add-only permission.

Open **… → Mentions and replies** or type `/mentions` to see your full `~handle` or `@handle` mentions and replies to your loaded messages. The list shows the newest first, skips muted speakers and includes messages outside your current search. Tap a message to clear the search and see it in context. **Load older chat** checks earlier messages.

While you're scrolled up, **@** beside the down arrow jumps to the next unread mention or reply in the current view.

| Input | Result |
| --- | --- |
| `/games` | Browse the arcade |
| `/play game [code]` | Open a specific game or room |
| `/draw` | Start Seven Draw |
| `/glow` | Resume Glowbug |
| `/play` or `/layer` | Open Layer 777 directly, alongside chat on wide screens |
| `/daily` | Play today’s puzzle |
| `/theme [name]` | Preview styles or set a theme |
| `/help [topic]` | Open or search the command guide |
| `/r [~name] text` or `/reply` | Reply to a selected line, the named user, or the last visible message from someone else |
| `/react [~name] 1–5` | Toggle 😹 🤍 👍 😮 🔥 in that order |
| `/mute ~name` or `/unmute ~name` | Hide or restore a speaker on this phone. Open `/muted` to see and undo mutes. |
| `//help` | Send the literal text `/help` |
| `/find words` | Filter loaded messages. Run `/find` alone to clear. Without an explicit target, replies and reactions use matching messages. |
| `/mentions` | Read mentions and replies in loaded chat, including ones you've already seen. |
| `/who` | [Recent speakers, game activity, open seats and Join links](#whos-playing) |
| `/older` | Fetch the previous page when available |
| `/presence on` or `/presence off` | Show or hide your public 7CLI tag and active count on 777. Repeat `/presence on` to refresh an enabled tag. Layer can take a minute to show the change. |
| `/roll [max]`, `/flip`, `/shrug [text]` | Send a roll, coin flip or shrug |
| `/logout` | Confirm sign-out for this phone |

If you tap a shortcut like `/roll`, `/flip` or `/react` while writing, the prompt keeps your draft in memory. Finish the command or tap **Return to draft** to get it back. Closing the app completely can discard unsent text.

Mutes are stored locally per account. If sign-in expires, signing back into the same account restores the unsent draft and reply while the app stays open. After a break, chat checks up to three extra pages for missed messages. Use `/older` for earlier pages.

Presence defaults to off. This phone remembers your choice for each account across restarts and sign-ins. Use `/presence off` to hide the tag again. Chat reads and posts go to RemiliaNET. The app sends recent handles to 777 to look up game tags. Turning on presence also reports activity and reactions to 777. Sign-out clears the local token and requests revocation. The app only refreshes chat in the foreground. Background notifications are outside this build.

## Verify on a Mac

Run in this directory with the Xcode toolchain selected.

```sh
swiftc -swift-version 6 -parse-as-library SevenDuo/Models.swift SevenDuo/Arcade.swift SevenDuo/Beetle.swift SevenDuo/Client.swift SevenDuo/Session.swift Tests/Contracts.swift -o /tmp/7cli-check
/tmp/7cli-check
swiftc -swift-version 6 -parse-as-library SevenDuo/ChatAttachments.swift Tests/AttachmentCheck.swift -o /tmp/7cli-attachments
/tmp/7cli-attachments
swiftc -swift-version 6 -parse-as-library SevenDuo/LayerPane.swift Tests/RadioCheck.swift -o /tmp/7cli-radio
/tmp/7cli-radio
xcodebuild -project SevenDuo.xcodeproj -scheme SevenDuo -configuration Debug -destination 'generic/platform=iOS Simulator' build
```

The checks use an in-memory account and a mock network transport. Simulator Debug launch arguments include `-demo` with optional `-guide`, `-draw`, `-glow`, `-daily`, `-styles` or `-arcade` and one optional layout override from `-terminal`, `-flex` or `-book`.
