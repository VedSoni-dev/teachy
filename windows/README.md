# Teachy for Windows (first preview)

Native Windows port of Teachy. Hold <kbd>Ctrl</kbd> + <kbd>Alt</kbd>, ask about anything on your screen, and Teachy answers out loud and points at the button you need. This is the small first version asked for in [issue #14](https://github.com/VedSoni-dev/teachy/issues/14), without the old course system.

## What works in this version

- **Hold Ctrl + Alt to talk.** A system-wide, listen-only keyboard hook starts recording while both keys are held and stops when either key is released.
- **Voice and typed questions.** Your speech is transcribed locally with Windows Speech Recognition (System.Speech). You can also type the question in the panel and press Enter or Ask.
- **Screen capture with context.** Teachy captures the primary screen, burns in the same invisible 24x16 pointing grid as the Mac app, reads the foreground window's interactive controls with UI Automation, and sends the question and screenshot to OpenRouter with your own API key (default model: Gemini 2.5 Flash, low cost). Teachy's own panel hides before the capture and Teachy's windows are excluded from captures, so it never points at itself. If you circle something with the mouse while holding Ctrl + Alt, the path is drawn on the model screenshot as a yellow chalk stroke and listed for the model.
- **Spoken answer.** The reply streams into the overlay bubble and is spoken aloud with Windows SAPI text to speech.
- **Cursor pointing.** The blue Teachy cursor glides to the target and pulses a ring around it. The model can point with `[POINT:ax:ID:label]` (exact UI Automation bounds), `[POINT:M7:label]` (grid cell) or `[POINT:x,y:label]` (screenshot pixels).
- **Tray icon and panel.** The panel holds the OpenRouter key, the model picker, the "Show Teachy" cursor toggle, the typed question box and the last answer. The key is encrypted at rest with Windows DPAPI (current user scope).

## Requirements

- Windows 10 or 11, x64.
- [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0) to build from source.
- An [OpenRouter API key](https://openrouter.ai/keys) with a little credit. OpenRouter bills per use, so check model prices at [openrouter.ai/models](https://openrouter.ai/models) and add credit first. The default is Gemini 2.5 Flash (vision, low cost); you can pick another model in the panel. This preview uses your own key directly and does not have publik sign-in yet.
- A microphone plus a Windows Speech Recognition language (Settings > Time & language > Speech) for voice input. Typing in the panel works without it.

## Build and run

```powershell
cd windows
dotnet build Teachy.sln
dotnet run --project Teachy.App
```

Run the unit tests:

```powershell
dotnet test Teachy.Engine.Tests/Teachy.Engine.Tests.csproj
```

Make a self-contained test build (no .NET install needed on the test PC):

```powershell
dotnet publish Teachy.App/Teachy.App.csproj -c Release -r win-x64 --self-contained true -o publish
```

The GitHub Actions workflow [`.github/workflows/windows-build.yml`](../.github/workflows/windows-build.yml) runs the tests, builds the app, publishes the win-x64 build and uploads it as the `Teachy-win-x64-test` artifact.

On first run the tray icon appears and the panel opens. Paste your OpenRouter key and click **Save key**. Hold **Ctrl + Alt** anywhere, ask about your screen, and let go. The answer appears next to the cursor and is spoken. The log is at `%USERPROFILE%\.teachy\windows-log.txt`.

## How it is built

| Project | Target | Purpose |
|---|---|---|
| `Teachy.Engine` | net8.0 | Platform-free logic: the `[POINT:...]` parser, 24x16 grid geometry, companion prompt, streaming OpenRouter client and model options. Runs and is tested on any OS. |
| `Teachy.Platform` | net8.0-windows | The OS layer kept from the old Windows port: push-to-talk hook, GDI screen capture with grid and chalk outline, UI Automation inspection, NAudio microphone recording, System.Speech transcription, SAPI text to speech, DPAPI config, data paths and log. |
| `Teachy.App` | net8.0-windows, WPF | Tray icon, panel window, click-through overlay cursor and the `CompanionManager` loop. |
| `Teachy.Engine.Tests` | net8.0 | xUnit tests for the platform-free engine. |

### Why native C# instead of the Electron shell

The removed Electron shell still needed the C# `Teachy.Platform` sidecar for the keyboard hook, screen capture, UI Automation, speech and DPAPI, and it duplicated the AI loop in TypeScript. The native WPF app uses the proven platform layer directly, needs only the .NET 8 SDK, and keeps the first version small. As a check, the old WPF tree from just before commit `389c940` builds with .NET 8 SDK 8.0.428 with 0 errors.

## What is not in this first version

- publik sign-in and publik credits (OpenRouter own key only)
- courses, drawings, background jobs, memory, MCP connectors and skills
- agent actions that click or type (UI Automation is read-only here, used for pointing)
- multi-monitor capture and pointing (primary display only)
- installer, code signing and auto-updates
- speech while the reply is still streaming (the full answer is spoken after the stream ends)

## What was tested and what still needs Windows

Tested here:

- The old `windows/` tree from before commit `389c940` builds with .NET 8 SDK 8.0.428 (0 errors, 3 manifest DPI warnings).
- This new solution builds with .NET 8 SDK 8.0.428, using `EnableWindowsTargeting=true` on Linux (0 errors, 1 manifest DPI warning, WFAC010).
- `Teachy.Engine.Tests` passes on Linux (21 tests).

Not yet tested on Windows (needs a real Windows 11 run):

- push-to-talk keyboard hook and microphone recording
- Windows Speech Recognition transcription and SAPI speech output
- GDI screen capture, the grid overlay and UI Automation element reading
- the overlay cursor, response bubble and pointing animation
- DPAPI key storage and a live OpenRouter request

## Privacy

Teachy only captures the screen while you ask a question. The screenshot goes to OpenRouter with your key. The API key is stored encrypted with Windows DPAPI and is never logged. Config lives in `%USERPROFILE%\.teachy\config-windows.json`; set `TEACHY_HOME` to use another folder.

## Notes

- On some international keyboard layouts AltGr reports as Ctrl + Alt. Push-to-talk needs a hold, so a quick AltGr tap does not start recording.
- The app manifest sets Per-Monitor-V2 DPI awareness so capture, cursor and UI Automation coordinates stay in physical pixels on scaled displays.
- The design system in `Teachy.App/DesignSystem.xaml` ("Chalkboard & Brass") is kept from the old Windows port.
