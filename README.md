<div align="center">

# Teachy

**An AI that lives next to your cursor on the Mac.**
Hold <kbd>control</kbd> + <kbd>option</kbd>, ask about anything on your screen, and Teachy answers out loud, points at the button you need, draws to explain, or does the job for you.

A **Windows preview** is also in [`windows/`](windows): hold <kbd>Ctrl</kbd> + <kbd>Alt</kbd>, ask about your screen, hear the answer and see Teachy point at the right button.

[![Download for macOS](https://img.shields.io/badge/Download-Teachy.dmg-black?style=for-the-badge&logo=apple)](https://github.com/VedSoni-dev/teachy-releases/releases/latest/download/Teachy.dmg)

[![Latest release](https://img.shields.io/github/v/release/VedSoni-dev/teachy-releases?label=release&color=3380ff)](https://github.com/VedSoni-dev/teachy-releases/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Website](https://img.shields.io/badge/website-tryteachy.com-3380ff.svg)](https://www.tryteachy.com)

[Website](https://www.tryteachy.com) · [Changelog](https://www.tryteachy.com/changelog.html) · [All releases](https://github.com/VedSoni-dev/teachy-releases/releases) · [Report a bug](https://github.com/VedSoni-dev/teachy/issues/new?template=bug_report.md)

![Teachy on macOS](clicky-demo.gif)

</div>

Teachy is free and open source. It grew from Farza's open-source [Clicky](https://github.com/farzaa/clicky), and when Clicky's new work went private, Teachy kept building in the open: the app, the prompts and every fix are here to read, fork and change. Not affiliated with HeyClicky.

## Install

1. **[Download Teachy.dmg](https://github.com/VedSoni-dev/teachy-releases/releases/latest/download/Teachy.dmg)** (Apple silicon, macOS 14.2 or later).
2. Drag **Teachy** to Applications and open it. Releases are signed and notarized by Apple, so it opens like any other app.
3. Grant the permissions it walks you through, one at a time: Microphone, Screen Recording and Accessibility.
4. Sign in with publik. It's free and needs no card.

Updates arrive on their own through Sparkle, or from **Settings → General → Check for updates**

<details>
<summary>macOS says Teachy "can't be opened"?</summary>

Builds older than 2.2, and builds you make yourself, aren't notarized. Right-click Teachy in Applications → **Open** → **Open**, or go to **System Settings → Privacy & Security** and click **Open Anyway**. You only need to do this once.
</details>

## Windows (first preview)

A native Windows app is in [`windows/`](windows). It is a small first version: hold <kbd>Ctrl</kbd> + <kbd>Alt</kbd> to talk, capture the screen, hear the answer and see Teachy point at the right button with the overlay cursor. It uses your own OpenRouter API key (OpenRouter bills per use, so add a small credit first) and does not have publik sign-in, courses, drawing, jobs, memory or connectors yet.

You need Windows 10 or 11 and the .NET 8 SDK:

```powershell
cd windows
dotnet build Teachy.sln
dotnet run --project Teachy.App
```

See [`windows/README.md`](windows/README.md) for the API key step, what works, what was tested and what is left.

## Paying for AI

Teachy needs an AI model to think with. You pick how it's paid for:

| | How | Cost |
|---|---|---|
| **publik** (default) | Sign in, add credit or a plan on publik when it asks. | publik's prices |
| **Your own key** | **Settings → Account → Your own key**, paste an [OpenRouter key](https://openrouter.ai/keys). Saving it moves all chat onto your key. | OpenRouter's prices, billed to you |

Signing in to publik is required either way, but it's free. With your own key you don't need any publik credit. A Vercel AI Gateway key works too (**Settings → General → Keys**). You can switch back any time from **Settings → Account**.

## What it does

| | |
|---|---|
| 🗣️ **Answers out loud** | Hold <kbd>control</kbd> + <kbd>option</kbd> and ask. It starts speaking within about half a second. |
| 👉 **Points the way** | The blue pointer flies to the button or menu you asked about. |
| ✏️ **Draws to explain** | Diagrams, arrows and live 3D scenes on top of your screen, narrated as they appear. Ask it to zoom, slow down or explain a part. |
| 🤖 **Does the job** | Hand off a task and keep working. Jobs plan, run in the background, and ask before they click, type or run anything. |
| ⌨️ **Types what you say** | Hold <kbd>fn</kbd> + <kbd>control</kbd> in any text field and talk. Double-tap for hands-free. |
| 🧠 **Remembers you** | Saved chats, a daily journal, and memory as plain Markdown in `~/.teachy/brain/` that you can open and edit. |
| 🧩 **Learns your apps** | Add skills from the [Skills Library](https://vedsoni-dev.github.io/teachy/skillmarket/) or write your own in Markdown. |
| 🔌 **Connects to your tools** | MCP connectors over stdio or HTTP, plus a Chrome extension for jobs that need your browser. |

**Privacy:** Teachy only sees your screen while you hold the shortcut, or while hands-free voice is on.

## Build from source (macOS)

You need macOS 14.2+ and Xcode 15+.

```bash
git clone https://github.com/VedSoni-dev/teachy.git
cd teachy
open leanring-buddy.xcodeproj
```

1. Pick the **leanring-buddy** scheme. The app is called Teachy; the project name is an old spelling.
2. Under **Signing & Capabilities**, set your Apple Development team so macOS keeps the permissions between builds.
3. Press <kbd>⌘</kbd> <kbd>R</kbd>.

Run day-to-day builds from Xcode. Building with `xcodebuild` in a terminal resets the macOS permissions and the app asks for them again.

Tests are plain scripts and don't need an Xcode test target, for example:

```bash
./scripts/tests/run_publik_session_tests.sh
./scripts/tests/run_brain_tests.sh
```

The full engineering map, conventions and the list of test scripts are in [AGENTS.md](AGENTS.md).

## What's in this repo

| Folder | What it is |
|---|---|
| [`leanring-buddy/`](leanring-buddy) | The macOS app (Swift, SwiftUI, AppKit) |
| [`windows/`](windows) | Windows preview app (.NET 8, WPF) |
| [`chrome-extension/`](chrome-extension) · [`native-host/`](native-host) | Browser helper that lets jobs work in Chrome |
| [`academy/`](academy) | The website and the Skills Library site |
| [`skillmarket-worker/`](skillmarket-worker) | Cloudflare Worker that counts skill downloads |
| [`worker/`](worker) | Cloudflare Worker proxy for optional services |
| [`skills/`](leanring-buddy/Skills/Library) | Built-in app skills (a shortcut to `leanring-buddy/Skills/Library`) |
| [`scripts/`](scripts) | Release, test and eval scripts |
| [`docs/`](docs) | Design notes, specs and research |

## Releasing (maintainers)

```bash
NOTARIZE=1 NOTARY_PROFILE=<profile> ./scripts/release.sh 2.6
```

Builds the DMG, signs and notarizes it, signs it for Sparkle, publishes it to [teachy-releases](https://github.com/VedSoni-dev/teachy-releases) and updates the appcast. Details in [`scripts/README.md`](scripts/README.md).

## Contributing

Issues and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md). Please report security problems privately: [SECURITY.md](SECURITY.md).

## License and credits

[MIT](LICENSE). Third-party notices are in [NOTICE](NOTICE).

Built on [Clicky](https://github.com/farzaa/clicky) by [Farza](https://x.com/farzatv). Thank you, Farza.
