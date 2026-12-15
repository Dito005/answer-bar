# Answer Bar

A macOS menu bar and Windows system tray study tool with a Chrome extension for audio questions and a local 30-question practice quiz.

## Windows x64

[Download the Windows ZIP](https://github.com/Dito005/answer-bar/releases/latest) and follow the [setup and keyboard guide](Windows/README.md).

## macOS build

Use an Apple silicon Mac with macOS 26, Xcode 26 command line tools, Python 3 and Chrome 116 or later. Run these commands from the repository root.

```sh
./build.sh
python3 register.py
open "build/Answer Bar.app"
```

The build uses ad hoc signing by default. Set SIGN_ID to a local signing identity to keep permissions consistent between builds. The build leaves existing apps in place. Quit any older instance before launching. Registration copies the bridge and extension into the current user's Application Support directory and registers the native messaging host for Chrome.

In chrome://extensions enable Developer mode and load the unpacked folder at `~/Library/Application Support/AnswerBar/Audio/Chrome`. Run registration again and reload the extension after Chrome code changes. Grant Accessibility, Input Monitoring and Screen Recording permissions when needed.

Right-click the dot to open Settings. Enter your own OpenRouter API key there. It is stored in macOS Keychain. Never add credentials or study documents to Git. The Chrome manifest contains the public extension identity used to calculate its ID.

## Practice

Run `python3 -m http.server 63419 --bind 127.0.0.1 --directory Practice` and open [guided practice](http://127.0.0.1:63419/). Use the picker to jump to matching, short answer or select-all questions. The built-in Show answer button works offline.

- Control + Option + Command toggles Shift mode. White means ready.
- Tap Shift alone in Chrome to request help. The dot pulses during processing.
- Command + Option captures the display under the pointer.
- A single choice appears as A–F. A checkmark confirms that a written answer, matching pairs or multiple answers were copied. Hover for details. Right-click to review the last result or error.

## Privacy and limits

Use only for authorized practice. Requests can cost OpenRouter credits. Shift sends question text and clips for audio questions. Without a player it can send a full screenshot of the display under the pointer. Hide unrelated content first. Other shortcuts may include added course files. Recording verification may send title and artist to MusicBrainz. The app keeps local status files in Application Support. Results can be wrong. Model availability depends on the account and provider.

## Local checks

```sh
swift Tests/chord.swift
mkdir -p build
swiftc -parse-as-library Sources/ListeningResult.swift Tests/testResult.swift -o build/testResult
build/testResult
```
