# Answer Bar for Windows x64

## First launch

1. Download the Windows ZIP from [Releases](https://github.com/Dito005/answer-bar/releases), extract everything and run **Install.cmd** as your regular Windows user. This copies the app to `%LOCALAPPDATA%\AnswerBar`, adds a Start menu shortcut and launches it. No administrator privileges, Python or separate .NET installation are needed. The executable is unsigned. Check the SHA-256 digest before running it.
2. Enter your own OpenRouter key in **Settings**. Select **Save**. Windows protects it with DPAPI for your user account. The ZIP contains no key. Do not put a key in Git or in Chrome’s extension files.
3. In Chrome open `chrome://extensions`, turn on **Developer mode**, click **Load unpacked** and choose `%LOCALAPPDATA%\AnswerBar\Chrome`. Use the folder created by the app. On updates click Reload on the extension. Use one regular Chrome profile.
4. Find the gray dot in the notification area by the clock. Check the hidden icons menu if necessary and drag the dot onto the taskbar. Right-click it for Settings, Practice quiz, Last result or error, or Quit.
5. Select **Practice quiz**. The local server runs only while the app is open. Enable Shift mode with **Ctrl + Alt + Windows**, release all three, then tap **Shift** alone in Chrome. The tray menu also has an Enable Shift mode toggle.

## Controls

| Shortcut | Action |
| --- | --- |
| Ctrl + Alt + Windows | Toggle the white ready dot on or off |
| Shift by itself, under 450 ms | Check the current Chrome question while enabled |
| Windows + Alt, then release | Capture the display under the pointer |
| Windows + Ctrl + A | Copy the current text selection and ask about it |
| Windows + Alt + A | Include a typed note with selected text |
| Windows + Ctrl + V | Use copied text or a copied image |

Windows or another application may reserve a shortcut. The tray menu provides screenshot and clipboard commands. Ordinary Ctrl + V remains Paste. Selecting text with the shortcut replaces the clipboard with the selection.

A gentle pulse indicates work. Single choices display A–F for eight seconds. A checkmark confirms a clipboard write for text, matching pairs, multiple answers or a select-all list. Orange indicates a problem. Right-click for the full message. Nothing selects or submits an answer in Chrome.

## Data and limitations

Only use on permitted practice material. The shortcut monitor tracks modifiers and shortcut combinations while the app runs. Requests use OpenRouter credits. Shift sends the question and accessible audio clips or a full display screenshot if no player is found. Some players need playback and a click on the extension. The other shortcuts can include up to 16,000 characters in file order from the reference files you add. Hide unrelated windows and private material before capture. Documents stay at their original paths. The app stores the list of paths locally.

This version includes full and trimmed practice clip identification. It does not include the Mac's on-device model, additional tone measurements, or MusicBrainz lookup. Results depend on model availability and may be incorrect. Use the practice page's built-in Check answer for offline scoring.

## Build and remove

From the repository root with the .NET 8 SDK, run `dotnet publish Windows -c Release -o dist`. The self-contained executable embeds the shared Chrome extension, public extension identity, fingerprint data and quiz. The Windows CI workflow runs `AnswerBar.exe --test` without network requests or real credentials.

To remove the app, quit it and remove Answer Bar Audio from Chrome. Remove the Answer Bar shortcut from the Start menu and the native host registration at `HKEY_CURRENT_USER\Software\Google\Chrome\NativeMessagingHosts\com.adeel.answerbar.audio`. Remove the Windows AnswerBar folder under LocalAppData only if you also want to discard its encrypted key and document list.
