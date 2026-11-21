# Prompt for your Claude Code

Clone https://github.com/anishmanchanda/golfai-swing-capture, open Claude Code in that folder, connect your Android phone, and paste this:

```text
Help me test this project on my Android phone from my Windows PC. Read CLAUDE.md and docs/ANDROID_TESTS.md first, then follow the tests in order.

How to work:
- Check what's already installed, and tell me what's missing before installing anything.
- First tell me my phone's model, chipset, Android version, RAM and free storage, and the label you'll use.
- Tell me each time you need me to do something on the phone, such as allowing USB debugging, pressing Start, or unplugging it. Wait for me to confirm.
- Run long video runs in the background and tell me when each video finishes. Don't let the PC sleep.
- Only touch this project's own app and its folder on my phone. Don't change my phone's settings without asking, and ask before deleting anything outside this repo.
- Don't use an Android emulator. Everything runs on the real phone.
- Stop if the phone gets too hot, and tell me.

How to report:
- Report every failure exactly as it happened, with the error text. Don't work around one silently.
- Don't change the swing rule or its thresholds to improve a result. If the app has a bug that blocks testing, explain it and ask before fixing it.
- Separate what you measured from what you inferred. Agreement with the iPad isn't accuracy.

When we finish, write results/<label>/NOTES.md, show it to me, and push the results branch once I say so. It should contain:
- phone details
- pose fps per video
- swings and clips per video
- lost clips and dropped frames
- comparison with the iPad
- the 30-minute heat test numbers
- anything that went wrong
```
