# 7CLI on Android

This is the smaller Android companion to the [iPhone port](../ios/README.md) of [Sneed’s 7CLI](https://github.com/sneedragon/7cli).

The [development APK](https://github.com/dexedrne/7cli/releases/tag/mobile-v0.1.0) runs on Android 9 and newer. Try the offline preview first, or sign in through the 777 browser page, approve the code and return to the app. The CLI token is encrypted using Android Keystore. This version keeps public presence off.

The current source shows the latest 50 messages, reply context and HTTPS attachment links. Tap a line to reply or use `/r ~name message`. With no name, `/r` uses your selection or the latest message from someone else. Tap the reply label to clear it. Type `//help` to send the literal text `/help`.

Use `/who` for speakers and `/find words` to filter chat. Tap the search label or type `/find` to clear it. `/help` opens the command list. `/logout` asks before signing out.

A pending approval stays encrypted on the device. Tap the code to reopen the browser or cancel the approval. If your sign-in expires, signing back into the same account restores your draft and reply while the activity remains open.

## Build

Install JDK 17 or later, the Android 35 SDK platform, Build Tools 35.0.0 and zip. Set `ANDROID_HOME` to the SDK root. Run `./build.sh` inside this folder. The script uses the shared app icon and license, creates a local development key, signs the APK and checks its signature. The output is `build/7CLI-Android.apk`. A different signing key requires a fresh install.


## Offline Android checks

Run `./build.sh --test` to build a separate APK with no internet permission. On a dedicated emulator, install it and start the checks with the commands below. Each run needs a fresh test app installation or cleared test app data.

```sh
adb install -r build/7CLI-Test.apk
adb shell am start -n quest.dexedrne.sevenduo.test/quest.dexedrne.sevenduo.Offline
adb logcat -s SevenChecks:I AndroidRuntime:E
```

Look for a new `PASS` line. The test activity uses local responses for sign-in, token refresh, a delayed chat poll and sending. It exercises the platform JSON parser, Keystore, activity recreation and reply composer.
