# Teachy - Agent Instructions

<!-- This is the single source of truth for all AI coding agents. CLAUDE.md is a symlink to this file. -->
<!-- AGENTS.md spec: https://github.com/agentsmd/agents.md — supported by Claude Code, Cursor, Copilot, Gemini CLI, and others. -->

## Overview

macOS menu bar **assistant** in the HeyClicky mould. Hold the push-to-talk key, ask anything about your screen, and Teachy answers out loud, points and draws on screen, remembers you (the Brain), and can do the thing for you (one-shot [DO:] commands, background agent jobs via [JOB:], Drive). When you'd rather click through it yourself, it walks you through step by step ([GUIDE:]). Tagline direction: "finally do the thing — jump into any tool, ask questions, and Teachy draws on your screen and helps you / does it for you."

There are no courses, lessons, teach-backs or learner models any more: the course stack (`ClickyCourse`, `CoursesManager`, `LessonPlayer`, the course HUD/dock, the Courses/Portfolio/Skills tabs) and the `TeachyEngine/` learning engine were removed in Nov 2026. All voice goes through one general voice turn (`CompanionManager.sendCompanionChatResponse`). The old `courses/` folder and its publishing script were deleted in Nov 2026. The `academy/` site is now the assistant landing page (`index.html`) plus `changelog.html`.

**Distribution:** Free, open source (MIT) macOS DMGs via GitHub Releases on the public `VedSoni-dev/teachy-releases` repo — DMGs, `appcast.xml` (Sparkle feed), `registry.json`, and the old course library live there; this code repo is public too. `scripts/release.sh` builds locally and publishes to that repo (appcast via the GitHub contents API). Releases since 2.2 are notarized (see below). Without `NOTARIZE=1` the script makes a **community build** (ad-hoc signed, no Apple notarization), whose first open needs System Settings → Privacy & Security → Open Anyway. `NOTARIZE=1 ./scripts/release.sh <version>` signs with the Developer ID in the keychain (Neocast Inc., team 749YZ5JL3X) via `scripts/sign_developer_id.sh` (inside-out, hardened runtime, real entitlements file), then notarizes and staples both the app and the DMG; it needs a notarytool login: this Mac has one saved as `wrap` (shared with Wrap, same Neocast team), so run it with `NOTARY_PROFILE=wrap`. 2.2 was the first notarized release. Sparkle accepts updates across a signing change because the EdDSA key stays the same. Sparkle (`TeachySoftwareUpdater`) verifies EdDSA signatures before updating. The app still registers the `teachy://` URL scheme, but any `teachy://` link now just opens the notch (the old `teachy://install?url=` course installer is gone).

All API keys live on the Teachy proxy (local dev server or Cloudflare Worker) — nothing sensitive ships in the app.

## Architecture

- **App Type**: Menu bar-only (`LSUIElement=true`), no dock icon or main window
- **Framework**: SwiftUI (macOS native) with AppKit bridging for menu bar panel and cursor overlay
- **Pattern**: MVVM with `@StateObject` / `@Published` state management
- **AI Chat (Companion)**: OpenRouter free-tier models (default `google/gemma-4-31b-it:free` for vision) via proxy with SSE streaming. Anthropic Claude supported as legacy fallback when `OPENROUTER_API_KEY` is not set.
- **AI Agent**: Single OpenRouter loop (default `google/gemini-2.5-flash`) via `POST /v1/chat/completions`. Screenshots attach directly to the first message; the proxy upgrades text-only models (e.g. DeepSeek) to a vision model when images are present. Web search/fetch via OpenRouter server tools; Mac tools execute locally. **Connections**: Composio (planned) for SaaS; **OpenAPI connections** register dynamic tools from `~/.teachy/connectors/*.json` (legacy `~/.clicky/connectors/` still works) by parsing an OpenAPI 3 spec (`transport.type: openapi`). Legacy **Teachy HTTP** connectors (`transport.type: http`) use `/tools` + `POST /tools/{name}`.
- **Speech-to-Text**: AssemblyAI real-time streaming (`u3-rt-pro` model) via websocket, with OpenAI and Apple Speech as fallbacks
- **Text-to-Speech**: Local `NSSpeechSynthesizer` (ElevenLabs optional via worker when configured)
- **Screen Capture**: ScreenCaptureKit (macOS 14.2+), multi-monitor support
- **Voice Input**: Push-to-talk via `AVAudioEngine` + pluggable transcription-provider layer. System-wide keyboard shortcut via listen-only CGEvent tap. Every transcript (and the text box) goes through the one general voice turn: answer about the screen, point/draw, and do the task when asked ([DO:], [JOB:], [GUIDE:]).
- **Element Pointing**: Weaker vision models embed `[POINT:M6:label]` grid-cell tags (20×12 grid, columns A–T, rows 1–12). Screenshots include an invisible coordinate grid burned into the JPEG. The overlay parses tags and animates the cursor to the target.
- **Spatial mouse outline**: While push-to-talk is held, the user's mouse path is tracked. If they circle something on screen, a chalk stroke is burned into the model-facing screenshot and the touched grid cells are listed in the image label so the model knows what "this" refers to.
- **Concurrency**: `@MainActor` isolation, async/await throughout
- **Analytics**: PostHog via `ClickyAnalytics.swift`

### API Proxy (Cloudflare Worker + Local Dev)

The app never calls external APIs directly. All requests go through the Teachy proxy (`worker/src/index.ts` in production, `worker/local-proxy.mjs` for local dev). Base URL is read from `WorkerBaseURL` in Info.plist (default `http://localhost:8787`).

| Route | Upstream | Purpose |
|-------|----------|---------|
| `GET /health` | — | Proxy status + configured chat/agent models |
| `POST /chat` | OpenRouter (or Anthropic fallback) | Companion vision + streaming chat |
| `POST /v1/chat/completions` | OpenRouter | Background agent tool-calling loop |
| `POST /tts` | ElevenLabs (optional) | Cloud TTS audio (app uses local TTS by default) |
| `POST /transcribe-token` | `streaming.assemblyai.com/v3/token` | Short-lived AssemblyAI websocket token |

Worker secrets: `OPENROUTER_API_KEY` (primary), `ASSEMBLYAI_API_KEY`, `ANTHROPIC_API_KEY` (legacy fallback), `ELEVENLABS_API_KEY` (optional)
Worker vars: `CHAT_MODEL`, `AGENT_MODEL`, `ELEVENLABS_VOICE_ID`, `WORKER_REFERER`

Local dev:
```bash
cd worker && cp .env.template .env   # add OPENROUTER_API_KEY
npm run local                        # start proxy on :8787
npm run harness                      # validate all routes
```

### Key Architecture Decisions

**Menu Bar Panel Pattern**: The companion panel uses `NSStatusItem` for the menu bar icon and a custom borderless `NSPanel` for the floating control panel. This gives full control over appearance (dark, rounded corners, custom shadow) and avoids the standard macOS menu/popover chrome. The panel is non-activating so it doesn't steal focus. A global event monitor auto-dismisses it on outside clicks.

**Cursor Overlay**: A full-screen transparent `NSPanel` hosts the blue cursor companion. It's non-activating, joins all Spaces, and never steals focus. The cursor position, response text, waveform, and pointing animations all render in this overlay via SwiftUI through `NSHostingView`.

**Global Push-To-Talk Shortcut**: Background push-to-talk uses a listen-only `CGEvent` tap instead of an AppKit global monitor so modifier-based shortcuts like `ctrl + option` are detected more reliably while the app is running in the background.

**Shared URLSession for AssemblyAI**: A single long-lived `URLSession` is shared across all AssemblyAI streaming sessions (owned by the provider, not the session). Creating and invalidating a URLSession per session corrupts the OS connection pool and causes "Socket is not connected" errors after a few rapid reconnections.

**Transient Cursor Mode**: When "Show Teachy" is off, pressing the hotkey fades in the cursor overlay for the duration of the interaction (recording → response → TTS → optional pointing), then fades it out automatically after 1 second of inactivity.

**Notch Panel (boring.notch-inspired)**: A top-center `NSPanel` resizes for Home, Chat, setup and Settings while preserving the physical camera reservation. Closed: camera width with compact still pointer wings, or live activity while listening/thinking/speaking. Home and Chat share the header; Settings has a category sidebar. Hover opens; pointer exit or outside click collapses unless an interaction is active. First launch still gates permissions and onboarding. Reference clone: `reference/boring.notch` (gitignored).

## Key Files

| File | Lines | Purpose |
|------|-------|---------|
| `leanring_buddyApp.swift` | ~100 | Menu bar app entry point. Starts companion + Sparkle via `TeachySoftwareUpdater`. |
| `TeachySoftwareUpdater.swift` | ~70 | Sparkle auto-update controller — GitHub Releases feed + Check for Updates in Settings. |
| `Announcements/TeachyAnnouncement.swift` | ~55 | Bundled feature announcement catalog and stable-ID acknowledgement history. |
| `Announcements/TeachyAnnouncementController.swift` | ~150 | Presents once after sign-in/setup, retains the native window, resizes it with content, and allows manual reopening. |
| `Announcements/TeachyAnnouncementView.swift` | ~225 | Compact announcement window with live dictation shortcut and language controls. |
| `CompanionManager.swift` | ~2820 | Central state machine. Owns dictation, shortcut monitoring, screen capture, the general voice turn and its system prompt (`buildCompanionVoiceResponseSystemPrompt`), [GUIDE:] walkthroughs, local TTS, and overlay management. Tracks voice state, conversation history, chat/agent model selection, and cursor visibility. Layer 2 `executeActStep` runs `.act` guided-task steps via the agent tool loop with announce-before-act ordering; Layer 3 `reflectAndReplaceRemainingSteps` calls the reasoning model on divergence to revise the living plan. |
| `CompanionGuidedTask.swift` | ~160 | Ephemeral [GUIDE:] walkthrough model (`GuidedStepGoal`, `GuidedStepExecutionMode` `.coach`/`.act`, `AgenticStep`, `CompanionGuidedTask` with a replan cap) plus the [GUIDE:] / [DO:] / [CLIPBOARD:] / [REMEMBER:] tag parsers. |
| `GuidedTaskPlanner.swift` | ~335 | Model calls behind [GUIDE:]: `GuidedTaskPlanner` (screen-grounded plan, text-only fallback, replan on divergence) and `GuidedStepScreenChecker` (pass / partial / off track + visible error). |
| `TeachyGatewayKeyStore.swift` | ~80 | The person's own Vercel AI Gateway key (Keychain only; `AI_GATEWAY_API_KEY` env overrides). Powers Jev and the own-key chat path. |
| `TeachyJev.swift` | ~150 | Jev (`typesafe-ai/jev`) client via `https://ai-gateway.vercel.sh/typesafe/v1/systemone`: noul / choice / score questions, answer parsing, both error shapes. |
| `Core/SceneJevRouter.swift` | ~165 | One Jev call routes a live-3D-drawing follow-up the keyword rules missed: local control (zoom/speed), refine (with part), or the old path. |
| `TeachyDataPaths.swift` | ~35 | Resolves `~/.teachy/{connectors,brain}` with legacy `~/.clicky/` fallback for connectors. |
| `Brain/ChatSessionStore.swift` | ~400 | Saved chats on disk (index + full transcripts), switch/new/rename/delete, search, journal file. |
| `Brain/ChatSessionModel.swift` | ~430 | Pure rules: context window and compaction, cross-chat search, `JOURNAL.md` format. |
| `Core/ChatMemoryKeeper.swift` | ~200 | Background compaction, chat titles and journal entries via the router. |
| `ChatWindow/ChatSessionList.swift` | ~300 | Chat list model and the chat window's history sidebar. |
| `academy/` | — | Marketing site: assistant landing page (`index.html`, `site.css`, `app.js`) and `changelog.html`. Course store removed; `registry.json` kept for old installs. |
| `AgentToolResult.swift` | ~35 | Tool results with optional vision images fed back into the agent loop. |
| `BackgroundAgentSideDockWindow.swift` | ~470 | Side-docked Teachy mascot shown during a live Composio sync prompt (background-agent progress card removed as dead UI — the mascot dock, sync card, and their animations are still live). |
| `BackgroundAgentManager.swift` | ~470 | OpenRouter tool-calling agent loop. OpenRouter server tools for web search/fetch; Mac-native tools + browser cookie sessions + App Connectors run locally. |
| `AppConnectorManager.swift` | ~320 | Discovers `~/.teachy/connectors/*.json`, loads OpenAPI or Teachy HTTP connections, registers dynamic agent tools. |
| `AppConnectorManifest.swift` | ~175 | Connection manifest types, tool naming (`connector_id__tool_name`), seed manifest for Plant Maint demo. |
| `OpenAPIConnectorParser.swift` | ~150 | Parses OpenAPI 3 JSON specs into agent tool operations. |
| `OpenAPIConnectorTool.swift` | ~170 | Executes OpenAPI operations as HTTP requests. |
| `RemoteAppConnectorTool.swift` | ~80 | Legacy Teachy HTTP connector — `POST /tools/{name}`. |
| `connectors/plant-maint/server.mjs` | ~200 | Reference Plant Maintenance ERP — REST API + `GET /openapi.json`. |
| `ComposioConnectionManager.swift` | ~220 | Monitors frontmost app, detects Composio-supported apps, shows sync prompt dock with haptic. |
| `ComposioFrontmostAppMapping.swift` | ~75 | Maps macOS bundle IDs / app names to Composio toolkit slugs. |
| `worker/src/composio.ts` | ~120 | Composio proxy routes: `/composio/connections`, `/composio/connect`. |
| `BackgroundAgentTool.swift` | ~150 | Tool protocol and registry: bash, files, AppleScript, UI, screen capture, browser cookies. |
| `ChromiumBrowserCookieReader.swift` | ~370 | Decrypts cookies from Chrome, Brave, Arc, and Edge. |
| `SafariBinaryCookiesReader.swift` | ~150 | Reads Safari Cookies.binarycookies. |
| `BrowserSessionStore.swift` | ~200 | Unified browser cookie access for authenticated_fetch. |
| `AgentMacNativeTools.swift` | ~400 | run_applescript, open_browser_tab, ui_action, capture_screen tools. |
| `Agent/Drive/ComputerUseTool.swift` | ~330 | `computer` tool: real computer use (screenshot, click, drag, type, key, scroll with the real pointer, HID-level CGEvents), judged by `ToolPolicy.classifyComputer` per app under the point; shares Drive's capture ids and takeover watch. |
| `AgentBrowserTools.swift` | ~120 | authenticated_fetch and list_browser_sessions tools. |
| `OpenRouterModelOptions.swift` | ~75 | Curated OpenRouter model list + `ClickyWorkerConfiguration` (proxy URL from Info.plist). |
| `LocalSpeechSynthesizer.swift` | ~45 | macOS `NSSpeechSynthesizer` TTS playback. |
| `NotchScreenGeometry.swift` | ~135 | Reads `NSScreen.auxiliaryTopLeftArea`; closed notch width/height. |
| `ClickyNotchSizing.swift` | ~40 | Open/closed sizes, corner radii, spring animations (boring.notch `matters.swift`). |
| `ClickyNotchShape.swift` | ~75 | Animatable notch silhouette (DynamicNotchKit / boring.notch). |
| `ClickyAudioSpectrumView.swift` | ~180 | Closed-notch spectrum bars + idle blinking face. |
| `ClickyNotchRootView.swift` | ~370 | Root notch UI — one `TeachyGlassSurface` in the notch shape: clear glass when closed, solid black when open; live activity, compact header navigation, spring open height. |
| `NotchWindowManager.swift` | ~310 | Dynamically sized floating panel, camera alignment, hover closure and editing/drag/menu guards. |
| `NotchPanelView.swift` | ~55 | Setup/sign-in routing, billing notice, compact Home/Chat and sidebar Settings workspace. |
| `NotchPanelSharedComponents.swift` | ~110 | Shared helpers for the notch panel: the free-function `openRouterModelPickerRow`. (`KeyboardKeyLabel` and `FlowLayout` moved to `DesignSystem.swift`.) |
| `NotchHomeTabView.swift` | ~60 | Compact greeting, live voice shortcut, Drawings/Routines/Integrations launchers. |
| `NotchSetupOnboardingView.swift` | ~575 | Setup stage router — permission choreography, one-time Automation explainer, API key setup, and the in-panel Teachy product tour (`TeachyOnboardingPage`). |
| `PermissionChoreographyView.swift` | ~430 | One-permission-at-a-time setup wizard: auto-fires system prompts, animated System Settings toggle mock, 1s poll auto-advances on grant. |
| `MenuBarPanelManager.swift` | ~103 | NSStatusItem lifecycle. Menu bar icon toggles the notch panel. |
| `OverlayWindow.swift` | ~881 | Full-screen transparent overlay hosting the blue cursor, response text, waveform, and spinner. Handles cursor animation, element pointing with bezier arcs, multi-monitor coordinate mapping, and fade-out transitions. |
| `CompanionScreenCaptureUtility.swift` | ~132 | Multi-monitor screenshot capture using ScreenCaptureKit. Returns labeled image data for each connected display. |
| `ScreenGridAnnotationUtility.swift` | ~220 | Burns an invisible A-J / 1-8 coordinate grid onto screenshots before they are sent to vision models. Chalk-outlines user mouse circles and converts grid-cell POINT/DRAW tags to screen coordinates. |
| `MouseOutlineTracker.swift` | ~75 | Records the user's mouse path during push-to-talk for spatial "circle this" context. |
| `CompanionMouseOutlineContext.swift` | ~45 | Maps a mouse outline to touched grid cells and a spatial label for the model. |
| `ScreenGridDrawInstruction.swift` | ~55 | Parses `[DRAW:...]` model tags for visible chalk region highlights on the overlay. |
| `BuddyDictationManager.swift` | ~866 | Push-to-talk voice pipeline. Handles microphone capture via `AVAudioEngine`, provider-aware permission checks, keyboard/button dictation sessions, transcript finalization, shortcut parsing, contextual keyterms, and live audio-level reporting for waveform feedback. |
| `BuddyTranscriptionProvider.swift` | ~100 | Protocol surface and provider factory for voice transcription backends. Resolves provider based on `VoiceTranscriptionProvider` in Info.plist — AssemblyAI, OpenAI, or Apple Speech. |
| `AssemblyAIStreamingTranscriptionProvider.swift` | ~478 | Streaming transcription provider. Fetches temp tokens from the Cloudflare Worker, opens an AssemblyAI v3 websocket, streams PCM16 audio, tracks turn-based transcripts, and delivers finalized text on key-up. Shares a single URLSession across all sessions. |
| `OpenAIAudioTranscriptionProvider.swift` | ~317 | Upload-based transcription provider. Buffers push-to-talk audio locally, uploads as WAV on release, returns finalized transcript. |
| `AppleSpeechTranscriptionProvider.swift` | ~147 | Local fallback transcription provider backed by Apple's Speech framework. |
| `BuddyAudioConversionSupport.swift` | ~108 | Audio conversion helpers. Converts live mic buffers to PCM16 mono audio and builds WAV payloads for upload-based providers. |
| `GlobalPushToTalkShortcutMonitor.swift` | ~132 | System-wide push-to-talk monitor. Owns the listen-only `CGEvent` tap and publishes press/release transitions. |
| `ClaudeAPI.swift` | ~291 | Anthropic-format vision API client with SSE streaming. Used for companion chat through the proxy (OpenRouter or Anthropic backend). |
| `OpenAIAPI.swift` | ~142 | OpenAI GPT vision API client. |
| `ElevenLabsTTSClient.swift` | — | Removed — app uses `LocalSpeechSynthesizer` instead. |
| `ElementLocationDetector.swift` | ~335 | Detects UI element locations in screenshots for cursor pointing. |
| `DesignSystem.swift` | ~1020 | The design language in code ("Teachy looks like part of macOS", see `docs/DESIGN.md`): `DS.Colors` (Dark Mode system greys, label colours, the pointer colour as the tint), `DS.Fonts` (SF Pro at macOS sizes), `DS.Motion`, `DS.Haptics`, and the components every screen uses: `.teachyButton` (capsules), `.teachyIconButton`, `.teachyLinkButton`, `.teachyOption`, `.teachyTile` (system glass: Liquid Glass on macOS 26, a material before it, solid with Reduce Transparency, a frosted stand-in in off-screen renders), `.teachyGroup` (grouped-list container), `.teachyWell`, `TeachyRule`, `TeachySectionTitle`, `TeachyStatusMark` (SF Symbols), `TeachySwitch`, `KeyboardKeyLabel`, `TeachyPointerShape`, `FlowLayout`. Controls are drawn here rather than borrowed from AppKit because Teachy's panels never become the key window. |
| `ClickyAnalytics.swift` | ~121 | PostHog analytics integration for usage tracking. |
| `WindowPositionManager.swift` | ~262 | Window placement logic, Screen Recording permission flow, and accessibility permission helpers. |
| `AppBundleConfiguration.swift` | ~28 | Runtime configuration reader for keys stored in the app bundle Info.plist. |
| `TeachyPublikSession.swift` | ~140 | Publik sign-in state, account logout, stale-response protection, and account beacons. |
| `worker/src/index.ts` | ~220 | Cloudflare Worker proxy. OpenRouter primary; Anthropic/ElevenLabs/AssemblyAI optional. |
| `worker/src/openrouter.ts` | ~200 | OpenRouter format conversion (Anthropic SSE ↔ OpenAI) shared by worker and local proxy. |
| `worker/local-proxy.mjs` | ~305 | Local dev proxy — same routes as production worker. |
| `worker/harness.mjs` | ~350 | Backend test harness (`npm run harness`). |
| `worker/config.mjs` | ~70 | Shared env + model resolution for local proxy. |

## Build & Run

```bash
# Open in Xcode
open leanring-buddy.xcodeproj

# Select the leanring-buddy scheme, set signing team (required for Accessibility to persist across rebuilds), Cmd+R to build and run

# Known non-blocking warnings: Swift 6 concurrency warnings,
# deprecated onChange warning in OverlayWindow.swift. Do NOT attempt to fix these.
```

**Signing team required for dev:** Set your Apple Development Team in Xcode → Signing & Capabilities. Without it, macOS treats each rebuild as a new unsigned app and Accessibility permission won't stick.

**Do NOT run `xcodebuild` from the terminal** — it invalidates TCC (Transparency, Consent, and Control) permissions and the app will need to re-request screen recording, accessibility, etc.

## Notch UI (16 Nov 2026)

The compact black Home launcher (520×160pt) and embedded Chat (520×402pt) share the Home/Chat icon switcher. Settings grows to 800×650pt with a 200pt sidebar and one scrolling detail column. `NotchWindowManager` sizes the hosting panel for the selected page around its top-center anchor; sizes clamp to the display. The hosting envelope remains fixed during open/close. SwiftUI animates explicit closed/open silhouette dimensions, revealing full-size content from the camera without scaling text. Reduce Motion disables the morph. `TeachySettingsWorkspace` serves both the notch and a retained desktop Settings window opened from standalone chat. Drawings, Agents, Routines, Integrations and Memory are settings destinations. File drag-over selects Chat; the shared composer draft survives popping out. The notch uses a compact native text field; the detached chat keeps its multiline editor. Decorative composer outlines ignore hit testing, and the notch root owns file drops.

Closed idle keeps the real camera width plus symmetric 24pt wings and 8pt outer padding (249pt with a 185pt camera), or 48pt on notchless displays. Leaving the visible panel collapses after 180ms; re-entry, file dragging, native menus and active editing cancel closure. Chat pins while typing, dictating or selecting files. Outside click still collapses. Hover tests use the real manager with fixtures; `scripts/tests/run_chat_composer_focus_tests.sh` checks first-click focus and typing in a real nonactivating panel without reading app data. Rendering scripts do not read live app data. Use Xcode GUI for full Release builds and check live navigation after installing.

New UI files: `NotchChatView.swift` owns the embedded conversation and composer; `Settings/TeachySettingsPage.swift` defines destinations; `TeachySettingsWorkspace.swift` lays out the sidebar and page; `TeachySettingsPages.swift` and `TeachyInputSettingsPages.swift` bind controls to real settings; `TeachySettingsWindowController.swift` hosts desktop settings. Unsupported competitor billing/referral/account-deletion features are not presented as working Teachy features.

## Camera input setup (16 Nov 2026)

Settings → Camera input opens a separate, opt-in practice window. `CameraInput/CameraTrackingCapture.swift` owns the serial AVFoundation/Vision pipeline, mirrored preview, hand landmarks and pupil features; no camera frames leave the process or are written to disk. `CameraInputModels.swift` defines transient tracking samples. `CameraInputMath.swift` owns affine gaze calibration, smoothing and pinch hysteresis. `CameraInputController.swift` owns nine-target calibration and window lifetime; moving the window invalidates gaze calibration, and closing/minimizing stops capture. `CameraInputSetupView.swift` presents the camera preview and practice dots. This first setup does not move or click the system cursor; gaze is experimental and requires per-session calibration. Camera access is requested only by Start camera, with `NSCameraUsageDescription` explaining local processing. Tests: `bash scripts/tests/run_camera_input_tests.sh` and `bash scripts/tests/run_camera_lifecycle_tests.sh` (synthetic data; never open a camera).

## Feature announcements

`TeachyAnnouncement.releases` is newest-first, bundled and available offline. Add a stable ID and the minimum marketing version for each new feature announcement; do not change an ID for copy edits or key tracking to build numbers. Existing onboarded users see the latest eligible unseen announcement once sign-in, permissions and idle voice are ready. Fresh installs baseline eligible entries and use onboarding instead. Closing or Got it acknowledges it; Settings → Updates → What’s new can always reopen it. Account switching closes the window without acknowledging an unseen announcement. Sparkle remains responsible for update discovery, downloads and installation.

The dictation announcement uses `DictationShortcut` and `TeachySettings.dictationLanguage`, not duplicate preferences. Recording validates through `DictationController`, and dismissing cancels recording. The 440pt window fits content height, including long shortcuts and errors. Tests: `scripts/tests/run_announcement_tests.sh`; screenshots: `scripts/tests/render_announcement_shots.sh`. Both use isolated fixtures, not real login data.

## Screen annotations (16 Nov 2026)

Explicit circle/underline/highlight requests use `[MARK: screen=N | instruction]`, including single names or controls in Teachy itself; POINT only moves the pointer. `ScreenAnnotationRequest` validates the screenshot's numbered display; `CompanionManager` refreshes that same physical display before grounding marks. Legacy MARK tags still use the captured cursor display. `CompanionScreenCaptureUtility` includes interactive Teachy windows, excluding click-through overlays and private windows (`sharingType = .none`); the camera preview is explicitly private and stays out of model screenshots. `SceneAnnotationText` runs local Vision OCR off the main actor and supplies measured, normalized text bounds to the annotation model, reducing pixel/normalized coordinate confusion. `SceneDirector.annotationScene` is separate from persistent drawings, so marking a diagram/card never clears its target or changes its history. Narrated annotations pause three seconds before fading. Tests: `scripts/tests/run_screen_annotation_tests.sh`, `scripts/tests/run_annotation_text_tests.sh`, `scripts/tests/scene2/annotation-lifecycle/run.sh`. Synthetic live eval: `scripts/eval/run_annotate_eval.sh --only name,teachy,toolbar,code --strict`; no real screenshots are used by that eval.

## Drawing performance (15 Nov 2026)

- Daily installs should use Xcode **Product → Build For → Profiling** (Release), then copy the completed signed `Build/Products/Release/Teachy.app` to `~/Applications/Teachy.app`. The dev-install phase only handles Debug and runs before final signing; do not treat its copy as the finished signed build.
- App startup initializes `SceneDirector.shared` before Home is shown, so saved-drawing Replay works even before the first new AI request. Keep this eager registration when changing startup.
- 2D overlays use a finite timeline for reveal/fade intervals. Settled drawings and hold gaps do not request frames. New items restart the schedule; frozen replay snapshots remain deterministic. Check `scripts/tests/run_overlay_idle_tests.sh`.
- 3D controllers sleep both their timer and SceneKit after the settling interval. Commands, gestures, viewport changes, narration and reopening wake them; real motion stays active. No default decorative sway. Preserve the three-angle opening framing envelope used by narration.
- Cache immutable geometry bounds with weak keys; invalidate world bounds and label anchors on scene changes. Batch SceneKit flushes at actual geometry/transform boundaries. New mutation paths must invalidate and wake as appropriate.
- Run `scripts/tests/run_scene3_tests.sh` for idle/wake, geometry replacement, motion stopping, camera, labels and replay coverage. Its compiler failures must stop the script rather than run a stale executable.
- Swift 6.3.3 Release WMO crashes in `EarlyPerfInliner` on the generic `BackgroundAgentToolRegistry.Race` destructor. Its explicit `@_optimize(none)` destructor is a narrow workaround; the rest of the app remains optimized. Recheck before removing it after a compiler upgrade.

## Cloudflare Worker

```bash
cd worker
npm install

# Primary backend (recommended)
npx wrangler secret put OPENROUTER_API_KEY
npx wrangler secret put ASSEMBLYAI_API_KEY

# Optional
npx wrangler secret put ANTHROPIC_API_KEY   # legacy /chat fallback
npx wrangler secret put ELEVENLABS_API_KEY  # cloud TTS

# Deploy
npx wrangler deploy

# Local dev (create worker/.env from .env.template)
npm run local
npm run harness
```

## Code Style & Conventions

### Variable and Method Naming

IMPORTANT: Follow these naming rules strictly. Clarity is the top priority.

- Be as clear and specific with variable and method names as possible
- **Optimize for clarity over concision.** A developer with zero context on the codebase should immediately understand what a variable or method does just from reading its name
- Use longer names when it improves clarity. Do NOT use single-character variable names
- Example: use `originalQuestionLastAnsweredDate` instead of `originalAnswered`
- When passing props or arguments to functions, keep the same names as the original variable. Do not shorten or abbreviate parameter names. If you have `currentCardData`, pass it as `currentCardData`, not `card` or `cardData`

### Code Clarity

- **Clear is better than clever.** Do not write functionality in fewer lines if it makes the code harder to understand
- Write more lines of code if additional lines improve readability and comprehension
- Make things so clear that someone with zero context would completely understand the variable names, method names, what things do, and why they exist
- When a variable or method name alone cannot fully explain something, add a comment explaining what is happening and why

### Swift/SwiftUI Conventions

- Use SwiftUI for all UI unless a feature is only supported in AppKit (e.g., `NSPanel` for floating windows)
- All UI state updates must be on `@MainActor`
- Use async/await for all asynchronous operations
- Comments should explain "why" not just "what", especially for non-obvious AppKit bridging
- AppKit `NSPanel`/`NSWindow` bridged into SwiftUI via `NSHostingView`
- All UI follows `docs/DESIGN.md` and is built from the tokens and components in `DesignSystem.swift`. No `Color(hex:)`, `Color.white.opacity(…)` fills or raw `.font(.system(size:))` in views; if a token is missing, add it to the design system. After a visual change, render the view to PNG (`scripts/tests/render_*_shots.sh`) and look at it.
- All buttons must show a pointer cursor on hover
- For any interactive element, explicitly think through its hover behavior (cursor, visual feedback, and whether hover should communicate clickability)

### Do NOT

- Do not add features, refactor code, or make "improvements" beyond what was asked
- Do not add docstrings, comments, or type annotations to code you did not change
- Do not try to fix the known non-blocking warnings (Swift 6 concurrency, deprecated onChange)
- Do not rename the Xcode project directory or scheme (`leanring-buddy` — intentional/legacy). The shipping app display name is **Teachy**.
- Do not run `xcodebuild` from the terminal — it invalidates TCC permissions

## Git Workflow

- Branch naming: `feature/description` or `fix/description`
- Commit messages: imperative mood, concise, explain the "why" not the "what"
- Do not force-push to main

## Self-Update Instructions

<!-- AI agents: follow these instructions to keep this file accurate. -->

When you make changes to this project that affect the information in this file, update this file to reflect those changes. Specifically:

1. **New files**: Add new source files to the "Key Files" table with their purpose and approximate line count
2. **Deleted files**: Remove entries for files that no longer exist
3. **Architecture changes**: Update the architecture section if you introduce new patterns, frameworks, or significant structural changes
4. **Build changes**: Update build commands if the build process changes
5. **New conventions**: If the user establishes a new coding convention during a session, add it to the appropriate conventions section
6. **Line count drift**: If a file's line count changes significantly (>50 lines), update the approximate count in the Key Files table

Do NOT update this file for minor edits, bug fixes, or changes that don't affect the documented architecture or conventions.

## publik API
- Base URL: https://publikhq.com/api/v1 (OpenAI Chat Completions, Responses, Anthropic Messages)
- Models: publik-fast, publik-balanced, publik-smart only; never a vendor model name
- Sign in with publik: the publik module's gate runs at start-up, before the first screen; it also sends usage telemetry
- Key: per-install `pk_` from POST /installs, stored at the publik credential path; env PUBLIK_API_KEY / PUBLIK_API_BASE_URL override
- App token: publik-app-token.txt (public by design, committed) or PUBLIK_APP_TOKEN
- 402: show error.message plus error.top_up_url only
- Never print or log a key
- Docs: https://publikhq.com/llms.txt, https://publikhq.com/developers, https://publikhq.com/skills/api.md

### How Teachy uses it
- Listing: since 2.4 Teachy has its own listing, https://publikhq.com/teachy (slug `teachy`, repo VedSoni-dev/teachy, homepage tryteachy.com); `publik-app-token.txt` is that listing's token. Up to 2.3 it signed in through the builds hub listing `deckhand`, so updating users see Sign in with publik once more. publik reads releases from VedSoni-dev/teachy, so each release also goes there with the DMG attached (an image or installer asset; publik ignores asset-less releases and flags source zips). `TeachyHubBeacon` still reports `build: "teachy"` to https://builds.vedantsoni.com/api/beacon.
- `leanring-buddy/Publik.swift` is publik's Swift module, copied verbatim (only `appSlug`/`appVersion` set; bump `appVersion` with each release). Re-copy it from https://publikhq.com/sdk/publik.swift.md rather than hand-editing.
- `leanring-buddy/TeachyAIRouter.swift` is the only path to a model. Users never pick a model: the router maps each job to a tier (quickCheck → fast, coach/agent/write → balanced, plan → smart), falls back to the next tier on errors, remembers tiers that reject images, and never falls back on 402.
- `ClaudeAPI` and `BackgroundAgentManager.sendChatRequest` call the router; the agent's web tools are local (`web_search` → publik `/search`, `web_fetch` → local fetch).
- The "Use my own key" button on publik's gate is kept (publik requires it); that path uses the person's OpenRouter key with fixed open-weight models, still chosen per job.
- `worker/` still speaks OpenRouter; the macOS app no longer uses the worker for AI.
- Self-test: `PUBLIK_SELF_TEST=1 ~/Applications/Teachy.app/Contents/MacOS/Teachy` → `publik self-test: ok teachy <version>`.

### Account switching
- `TeachyPublikSession.swift` owns the sign-in gate and account state. Account → Log out removes this listing’s local Publik credential, clears account state, stops active AI work, and restarts sign-in. The browser’s Publik session is separate; users can sign out there to choose another account. A launch-time `PUBLIK_API_KEY` must be removed before switching.
- Logout preserves Teachy history, settings, and own-provider keys. The copied `Publik.swift` SDK is unchanged.
- `scripts/tests/run_publik_session_tests.sh` tests logout with temporary credentials and a fake Publik service; it never accesses the real login or network.

## Memory (the Brain)
- Source of truth: two plain Markdown files the person can edit, `~/.teachy/brain/PROFILE.md` (durable) and `~/.teachy/brain/VOLATILE.md` (current), plus `conversation.jsonl` (last 40 messages). Code: `leanring-buddy/Brain/`.
- `BrainStore.shared` is the only way in. It re-reads the files on every call (hand edits are picked up), writes atomically, and is safe from any thread.
- Every model call should include `BrainStore.shared.promptContext()`; the system prompt should include `BrainStore.shared.actionSchemaDescription`, and the model's memory actions go to `apply(actions:)`.
- Rules live in `BrainMemory.swift` (pure): de-dupe, "(xN)" counts for repeated mistakes, "Subject: value" replaces the older bullet, Recently/Screen memory are trimmed, prompt context never cuts a section.
- The older stores (engine-state.json facts and projects, UserDefaults learner profiles) are imported once by `BrainMigration` (it decodes the old JSON itself) and left in place. [REMEMBER:] facts go straight to `BrainStore.shared.remember(_, kind: .aboutMe)`.
- Never log memory contents. Screen memory is text only.
- Tests: `./scripts/tests/run_brain_tests.sh` (standalone, temp directory, never touches the real `~/.teachy`).
- **Learning (supermemory-style, 19 Nov 2026)**: `Brain/MemoryLearning.swift` (pure) + `ChatMemoryKeeper.learnFromNewMessages`. After every turn the new messages go to the model (job `.write`) with the current memory; it answers with remember/forget actions (same "Subject:" replaces, forget removes what is no longer true). Old chats are backfilled two per pass. Progress per chat: `~/.teachy/brain/learned.json`. What was learned in the open chat shows as a "Remembered: …" note in the thread. PROFILE.md gained "How I like things done" (`howToDoThings`) and "Likes and favourites" (`likes`).
- **Recall**: `Brain/MemoryRecall.swift` (pure ranker: rarity-weighted word coverage + BM25 + on-device `NLEmbedding` meaning match + fact/recency boosts) and `Brain/BrainStore+Recall.swift` (gathers every fact, journal line and saved chat message; embeddings cached per launch). `recallPromptSection(forQuestion:)` runs on every voice turn and agent job (off the main actor), not only on "remember / last time" cues. Tests: `scripts/tests/run_memory_recall_tests.sh`.

### Coding tools for agent jobs (16 Nov 2026)
`Agent/Coding/CodingTools.swift` (tools) and `CodingToolSupport.swift` (pure helpers), modelled on Claude Code's tool set: `read_file` (numbered lines, `offset`/`limit`), `edit_file` (exact `old_string` → `new_string`, unique unless `replace_all`, returns a unified diff), `grep` (rg if installed, else `grep -rEI`; `files` or `content` output; secret-looking files hidden), `glob` (`**` patterns, newest first), `list_directory`, and `bash` with `working_directory`. A job can have a `projectDirectory` (`AgentJobRequest` / `JobLaunch` / `runTask`); without one, a path to a git repo in the request text is used. Project jobs get a coding guide plus the repo's AGENTS.md / CLAUDE.md (6 KB cap) in the prompt. Policy: reads inside the project are safe (except secret-looking files), edits inside it need consent (auto mode runs them), credential / login-startup paths always ask. Tests: `scripts/tests/run_coding_tools_tests.sh`.

### Connect suggestions (29 Nov 2026)
"Want to connect Teachy to Linear?": when the frontmost app or browser tab fits a one-click connector in `ConnectorCatalog` that isn't added yet, a black card grows out of the notch with a carousel of example asks ("File a bug for the login crash", turning every 2.8 s, held still on hover, dots to pick) and Connect / Not now / Don't ask about X. Pure rules in `Connectors/ConnectSuggestion.swift` (`ConnectSuggestionRules`: 21 targets with bundle IDs, hosts matched with subdomains, and examples; 10 min cooldown between any two cards; Not now snoozes that service for 7 days; Don't ask is forever; 4 s dwell before showing). `Connectors/ConnectSuggestionCenter.swift` watches app activation plus a 3 s timer for tab changes, and holds `ConnectSuggestionPresenter` (non-activating panel flush under the notch via `AgentNotchLayout.frame(offset: -gapUnderNotch)`). Connect calls `ConnectorCenter.addFromCatalog` (browser sign-in for OAuth), reuses the saved connector on Try again, and waits up to 2 min for `.connected`; key-based entries (GitHub) open Settings → Integrations instead. Never shows while Teachy talks, runs a job, drives an app, shows suggestions, has the notch open, or before sign-in/onboarding. Browser tabs are read only when Automation is already granted (`BrowserActiveTabReader.activeTabURL(withoutPrompting:)`, `AEDeterminePermissionToAutomateTarget` with no prompt). Setting: Privacy → Suggest connections (`connectSuggestionsEnabled`, on by default). History in UserDefaults `teachy.connectSuggestions.history`. Google Calendar/Gmail have official MCP servers (`calendarmcp.googleapis.com/mcp/v1`, `gmailmcp.googleapis.com/mcp/v1`) but need a pre-registered OAuth client, which `McpOAuth` (dynamic registration only) can't do yet. Tests: `scripts/tests/run_connect_suggestion_tests.sh`.

### Skills and the Skill Market (19 Nov 2026)
App skills (`Skills/SkillLibrary.swift`, one Markdown file per app/site) can now be added by people. The **Skills Library** window (`Skills/SkillsLibraryView.swift`, `SkillsLibraryWindowController.swift`), modelled on HeyClicky's Skills Library: header with Create a skill / Add from file, category chips (All, My skills, categories), a list of emoji tiles with "by author", and a detail pane (Name.md, New badge, Good for tags, headline, description, Inside this skill, Created by, one white `.prominent` Add skill button). Settings → Skills (`Settings/TeachySkillsSettingsPage.swift`, state in `Skills/SkillStore.swift`) opens it and lists your skills (Edit / Show in Finder / Remove to Trash) and the built-in ones; Home has a Skills button. Optional front matter for the library: `icon`, `headline`, `description`, `goodFor`, `highlights`, `added`, `category`. Pure rules in `Skills/SkillMarket.swift`: listing IDs, `index.json` decoding, file validation (≤32 KB, parses, has bundleIds or sites, market file must carry its listing's `id`), version compare, `teachy://skill?url=https://…` links. Market files install as `~/.teachy/skills/<id>.md`; front matter adds `id`, `version`, `author`. Installs from a `teachy://skill` link or a file open the library on the waiting skill and need Add skill (closing the window drops it); Add skill on a market listing installs straight away. The market site is `academy/skillmarket/`, the same library layout as a dark window on the light site (served at https://vedsoni-dev.github.io/teachy/skillmarket/): `skills/<id>.skill.md`, `index.json` built by `node scripts/build-skillmarket.mjs` (`--check` in tests), `README.md` is the publishing guide (submissions are pull requests). Seed skills are authored as "Teachy". **Download counts**: `skillmarket-worker/` (Cloudflare Worker `teachy-skillmarket` + D1 `teachy-skillmarket`, https://teachy-skillmarket.vedantn06soni.workers.dev): `GET /counts`, `POST /count {id, source}`. The app posts once when a market skill is first added (not on updates), the site posts on Download (its Add to Teachy is counted by the app). One count per visitor per skill per day via a keyed IP hash (`SALT_SECRET`) kept two days; IDs must be in the published index. Shown as "N downloads" in the library footer (app and site) and in the site's list rows. Tests: `scripts/tests/run_skill_market_tests.sh`; shots: `scripts/tests/render_skill_market_shots.sh`. Publish the site with `./scripts/publish-academy.sh`.

### Saved chats, context compaction and the journal (16 Nov 2026)
Works like a coding harness's sessions (Claude Code / Codex): every chat is kept whole, the model sees a summary of the old part plus the recent part word for word, and a dated journal carries memory across days.
- `Brain/ChatSessionStore.swift` (`BrainStore.shared.sessions`): `~/.teachy/brain/sessions/index.json` (every chat: title, dates, `compactSummary` + `summarizedMessageCount`, `journaledMessageCount`, the open chat) and `sessions/<id>.jsonl` (the full chat, never trimmed). `BrainStore.appendMessage` writes to the open chat and still to the 40-message `conversation.jsonl`. The old `conversation.jsonl` is imported once as the first chat. A question after 6 h idle starts a new chat by itself. `forget`/`forgetEverything` reach every chat and the journal.
- `Brain/ChatSessionModel.swift` (pure): `ChatContextWindow` (what is sent: recent messages within 14k chars after the summary; fold when the unsummarised part passes 20k chars, keeping the last 12; recall cues; the prompt section), `ChatSearch`, `ChatJournal` (`~/.teachy/brain/JOURNAL.md`, one `## yyyy-MM-dd (Weekday)` section per day, hand-editable).
- `Core/ChatMemoryKeeper.swift`: background pass after each voice turn, on chat switch and every 10 min: compacts the open chat (job `.write`), gives a new chat a model title (`.cleanup`), and journals chats that went quiet for 20 min (`.cleanup`, 1–3 lines or NOTHING).
- Voice turn: history comes from `sessions.historyForVoiceTurn()`, and `sessions.contextPromptSection(forQuestion:)` adds the chat summary, how the previous chat ended (for a new chat), older chats that match a "yesterday / last time…" question, and the recent journal.
- Agent jobs get the recent journal in their system prompt and a read-only `search_past_chats` tool (`Agent/PastChatsTool.swift`: search every chat, or read the end of one by `session_id`).
- UI: `ChatWindow/ChatSessionList.swift` (list model + `ChatSessionSidebarList`: New chat ⌘N, chats grouped Today / Yesterday / Previous 7 / 30 days / Older, search across all chats, Rename/Delete on right-click); `ChatSessionList+Shared.swift` binds it to the Brain. Timeline rows (jobs, drawings) carry the `sessionID` they were posted in. The notch chat has a New chat button.

## Rebuild status (14 Nov 2026) — read this before the older sections above
Direction: Teachy is a full HeyClicky competitor; the course/teaching system was removed entirely. Plan: `docs/PARITY-PLAN.md`. Competitor inventory: `docs/research/`.
- **Voice turn** (`CompanionManager.sendCompanionChatResponse`): one streamed call on job `.voice`; `Core/StreamingSpeechFeeder` + `Core/StreamingSpeechSegmenter` speak each sentence as it completes through `LocalSpeechSynthesizer`'s stream queue (publik speech, local voice fallback). `Core/StreamIdleGuard` ends streams that never close. Actions are still bracket tags ([POINT:], [DO:], [GUIDE:], [CLIPBOARD:], [REMEMBER:], [SHOW:]); structured actions are not built yet.
- **Routing** (`TeachyAIRouter`): jobs voice/coach/agent/scene/plan → smart first; quickCheck/cleanup → fast; write → balanced. `reasoningEffort(for:)` sets minimal/low per job (this is what makes voice fast). `PublikAudio` does transcription and speech.
- **Drawing engine** (`Scene/`, spec `docs/SCENE-SCRIPT.md`): the model streams a line-based scene script; `SceneSession` renders overlay shapes, cards and SceneKit 3D with simulations. `Core/SceneDirector` starts one when a reply carries [SHOW: …]. Demo without AI: `TEACHY_SCENE_DEMO=<sample>`. `SceneScriptPrompt` defaults structured explanations (including software, layers, algorithms and flows) to labeled geometry and connections; cards are for requested text references, calculations, charts and photos. `[SHOW:]` preserves the requested subject, medium and relationships even when the subject is mentioned on screen; `[MARK:]` locates actual screen elements. Presentation regressions: `scripts/eval/run_scene_eval.sh --only oslayers,agentloop,network,textcard,chart --no-refine --strict`; `SceneQuality` checks expected presentation as well as syntax. The overlay is transient screen annotation, not a persistent diagram canvas.
- **Dictation** (`Dictation/`): hold Fn+Control, double-tap for hands-free. `DictationController.shared.startWhenReady()` from the app delegate.
- **Memory** (`Brain/`): see "Memory (the Brain)". Injected into the voice prompt; conversation persisted.
- **Connectors** (`Connectors/`): MCP client with no dependencies — stdio (local command) and HTTP (streamable, with HTTP+SSE fallback), API key or browser sign-in (OAuth + PKCE). `ConnectorCenter.shared` owns the list (`~/.teachy/connectors/mcp.json`, secrets only in the Keychain) and gives the agent tools named `mcp__<connector>__<tool>`, each with an `mcpRisk`. Settings section: `ConnectorsSection()`. Tests: `scripts/tests/run_connectors_tests.sh`. The Composio poller is switched off, pending deletion.
- **Agent jobs, permission gate, Drive** (`Agent/`): every tool call goes through `BackgroundAgentToolRegistry.invoke` (`Agent/AgentToolRegistry.swift`), which classifies it with `ToolPolicy` (safe / needsConsent / alwaysAsk / blocked, incl. a conservative shell reader), checks `ConsentLedger` (allow once / for the job / always per tool+app / not now for 30 min) and asks through `ConsentPrompter` (card under the notch). Tools are private to the registry: there is no other way to run one. `AgentJobRunner` (`Agent/AgentJob.swift`) is the loop: plan via the `update_plan` pseudo-tool, 25 steps / 10 min budget, per-call timeouts, same failure twice = change approach; jobs are published on `AgentJobCenter.shared.jobs` and shown by `AgentJobCardView`. Drive (`Agent/Drive/`) is accessibility-first control of one app: `drive_snapshot` then `drive_press` / `drive_set_text` / `drive_menu` / `drive_key` / `drive_scroll`, `drive_click_point` last (screenshot pixels + `capture_id`, converted by `DriveCoordinates`); every action re-reads the window and returns a diff; Escape, a click or a 40 pt mouse move stops the job (`DriveTakeoverMonitor`); password / code / card fields hand back. `ui_action` is gone. Guided-step `.act` turns get `ToolPolicy.guidedStepToolNames` only (read-only tools + Drive) via `BackgroundAgentManager.runScopedToolTurn`; `BackgroundAgentManager.runTask` is the full-toolset job entry (nothing calls it yet). Browser-cookie tools are blocked unless `teachy.agent.allowBrowserCookies` is set in UserDefaults.
- **Tests** (no Xcode test target needed): `scripts/tests/run_segmenter_tests.sh`, `run_brain_tests.sh`, `run_dictation_tests.sh`, `run_scene_tests.sh`, `run_agent_tests.sh`, `run_connectors_tests.sh`, `run_uiextras_tests.sh`. Model eval: `scripts/eval/run_scene_eval.sh`.
- **Builds**: use `SKIP_DEV_INSTALL=1` with xcodebuild unless you mean to replace `~/Applications/Teachy.app`.
- **Not built yet**: a voice entry point that starts a full agent job (`runTask` has no caller), named agents, streaming in the agent loop, Drive verified on real apps, MCP connectors, routines, walkthrough rewrite + skill files, Chrome extension, realtime voice, settings UI, new onboarding.

- **Second batch (14 Nov 2026, evening)**: dictation types while you speak and corrects on release (`Dictation/DictationSession.swift`, `DictationSpeedPolicy.swift`); `[WRITE:]` drafts into the focused field (`Writing/`); chat window + attachments + whole-document reading (`ChatWindow/`, `Documents/`); hands-free voice, reply language, screen memory, mic failover (`Voice/`); concurrent jobs, history, named agents, routines (`Agent/`, `Agent/Routines/`), connector catalog (`Connectors/ConnectorCatalog.swift`); Chrome extension + native host + bridge (`chrome-extension/`, `native-host/`, `Browser/`); walkthroughs via `[WALK:]` (`Walkthrough/`) and app skill files (`Skills/Library/*.skill.md`); drawings narrate themselves, `[MARK:]` draws on the live screen, photos, replay and video export (`Scene/`, `Core/SceneDirector.swift`).
- **Dead code to delete**: the old guided task in `CompanionManager.swift` (`activeGuidedTask`, `[GUIDE:]`, `presentGuidedTaskPlan`, `executeActStep`, `reflectAndReplaceRemainingSteps`), `GuidedTaskPlanner.swift`, most of `CompanionGuidedTask.swift`. `[WALK:]` replaces it.
- **Design language (14 Nov 2026, night)**: every screen was redrawn to `docs/DESIGN.md`: Teachy looks like part of macOS (SF Pro, system glass for the notch (clear when closed, frosted when open) and everything that floats, only the camera housing black, grouped lists as in System Settings, system-style capsule buttons and switches, SF Symbols, the pointer colour as the one tint, springs). Kit shots: `scripts/tests/render_design_shots.sh`; Home tab shots: `scripts/tests/render_home_shots.sh`; onboarding, permissions and publik gate shots: `scripts/tests/render_onboarding_shots.sh`. Off-screen renders show glass as a dark frosted stand-in. Real Liquid Glass is checked with `scripts/tests/run_notch_demo.sh` (the real `ClickyNotchRootView` in an on-screen window over a stand-in desktop, opening and closing; `--record DIR` writes mp4 and gif); it has not been looked at in the installed app yet. Known: `run_chrome_e2e_tests.sh` fails to compile (its file list lacks `Agent/ToolPolicy.swift`); that predates the redesign.
- **More tests**: `run_dictspeed_tests.sh`, `run_dictation_shortcut_tests.sh`, `run_microphone_tests.sh`, `run_docs2_tests.sh`, `run_voice2_tests.sh`, `run_agents2_tests.sh`, `run_chrome_tests.sh`, `run_chrome_e2e_tests.sh`, `run_walk_tests.sh`, `run_scene2_tests.sh`; evals `scripts/eval/run_annotate_eval.sh`. Parallel-builder rules: `docs/BUILDER-RULES.md`.
- **How Teachy acts (19 Nov 2026)**: Settings → Agents → "How Teachy does things" (`Settings/TeachyActionPreferencesSection.swift`). Websites: Let Teachy choose / My Chrome / Teachy's own browser / My screen (`TeachyWebControlPreference`); mouse and keyboard: Allowed / Ask first (default) / Never (`TeachyPointerControlPreference`). `Agent/TeachyActionPreferences.swift` removes ruled-out tools from each job and adds a prompt section; "Ask first" sets `ToolPolicyDecision.bypassesAutoMode` so the consent card appears for pointer moves even in auto mode. Learned habits in "How I like things done" win per site. Tests: `scripts/tests/run_action_preferences_tests.sh`; shots: `scripts/tests/render_action_preferences_shots.sh`.
- **Auto permissions, computer use, built-in browser (15 Nov 2026)**: `ConsentLedger` auto mode is on by default (`TeachySettingsKey.agentAutoPermissions`, Settings > Privacy): needsConsent runs unasked, alwaysAsk still asks, blocked stays blocked. The `computer` tool gives jobs real pointer/keyboard control. `ConnectorCenter` seeds Microsoft's open-source Playwright MCP once as connector `browser` (`npx -y @playwright/mcp@latest`); `ToolPolicy.classifyBuiltInBrowser` makes clicks on send/buy/delete controls, password/card fields, uploads and page code always ask. Teachy's own `browser_*` tools are hidden from jobs unless its extension is connected.
- **Proactive voice turn (15 Nov 2026)**: the voice prompt now tells Teachy to own the outcome, bias to action, go one step beyond and mark the screen unasked (Codex/opencode-style agent instincts, consumer tone). `Core/VoiceTurnDepth.swift` sends teach/explain/debug questions with reasoning `low` and 2048 tokens plus a "deep" prompt section; commands stay minimal. New `[OPEN: url]` tag opens up to two http(s) links while Teachy talks (`VoiceOpenLinks`). Tests: `scripts/tests/run_voice_depth_tests.sh`.
- **Tap the screen + eye tracking (16 Nov 2026)**: Settings → Touch & Eyes (`Settings/TeachyTouchAndGazeSettingsPage.swift`), both off by default. **Tap to talk** (`Touch/`): a tap beside the camera shades the ambient light sensor and jolts the lid, so `ScreenTapSensor` reads the sensor processor's light, accelerometer, gyroscope and lid-angle HID devices (`AppleSPUHIDDevice`) on its own thread and `ScreenTapRecognizer` (pure, `ScreenTapSignalProcessing.swift`) accepts only a light dip that recovers within 0.9 s with an accelerometer + gyroscope jolt at the same moment, after the lid has held still 2.5 s. `ScreenTapController` follows the setting and pauses on sleep/lock; `CompanionManager.handleScreenTap` treats the first tap as pressing the talk key and the next as releasing it (45 s auto-send). Apple-silicon MacBooks only; desktops show "unavailable". The light + motion fusion idea comes from Sentient OS (AGPL); no Sentient code was copied, keep it that way. **Eye tracking** (`EyeTracking/`): `GazeCameraReader` (AVFoundation + Vision face landmarks and pupils, frames never stored) → `GazeEyeFeatures` → `GazeRegressionModel` (ridge regression fitted by the 9-dot `GazeCalibrationWindowController`, saved in UserDefaults `teachyGazeCalibration`) → `GazeOneEuroFilter` (screen-fraction units) → `GazeTracker` keeps 12 s of gaze in memory. The talk key marks the question window (plus 1.2 s lead-in; hands-free/typed turns use the last 3 s); `CompanionGazeContext` turns the longest fixation into highlighted grid cells on that screen's screenshot and a "[Eye tracking: …]" hint on the transcript. Webcam gaze is coarse (about a cell). `NSCameraUsageDescription` is in Info.plist. Tests: `scripts/tests/run_touch_gaze_tests.sh`; shots: `scripts/tests/render_touch_gaze_shots.sh`. Not yet checked on a real MacBook or a live camera.
- **Still not built**: Windows/iOS, notarized release, new onboarding, bundling the Chrome helper into the app, structured actions (tags are still free text).

## Live graphics controls and annotations

`SceneDirector.adjustImmediately` handles conservative whole-request zoom/recenter and motion-speed commands before CompanionManager captures the screen or calls a model. It preserves the model and records replayable camera/`set scene-motion bind=timescale` commands. Semantic additions such as airflow remain on the in-place refinement path. Pause affects procedural, physics and move/explode action clocks; camera and narration retain wall time.

Scene narration uses `speak(sentence, onStarted)` with a one-shot backend playback-start callback, not a network-latency timer. LocalSpeechSynthesizer forwards actual player/delegate starts; muted output starts with its caption. Director generation checks reject interrupted callbacks, and a voice that returns without starting still releases queued geometry.

Only production screen annotations opt into `SceneSession.enableLiveAnnotationTracking()`. The tracker resolves a small accessibility target once, retains its handle, and reads target frames off the main actor while marks are active. Geometry updates preserve reveal/expiry timestamps; missing, clipped, covered, or identity-changed targets hide. Unsupported targets stay static. No OCR reacquisition, cross-display migration, or target-resize tracking is implemented. Headless/replay scenes never enable tracking. Do not replace this with repeated AI/screenshot calls or a permanent render timer.

Focused verification: `scripts/tests/run_annotation_tracking_tests.sh`, `scripts/tests/run_live_adjustment_tests.sh --engine`, `scripts/tests/scene2/annotation-lifecycle/run.sh`; renderer idle regressions live in `scripts/tests/run_scene3_tests.sh`. Full app builds still use the Xcode GUI.

### Direct 3D canvas access

`SceneCanvasRoute` routes explicit owned-canvas follow-ups before screenshots/vision; external app/screen requests keep the screen route. Every general voice prompt includes the live canvas context. Scene refinements receive current engine state (IDs, hierarchy, local/world transforms, bounds, visibility, motion, camera), with requested parts prioritized. Never infer Teachy's own model from screenshot pixels when its engine is available.

The agent registry exposes `canvas_inspect` (64-part pages via `offset`, or exact `part_ids`) and `canvas_edit` (newline TeachyScene commands). Chat accepts `/canvas inspect` and `/canvas <commands>`. Both edit routes use SceneDirector's validated batch API and return fresh state; no shell subprocess or screenshot is involved. Unsupported/unknown-target batches are rejected before any edits. New geometry uses fresh IDs; existing objects use `set ID at=… rotation=… scale=… color=… opacity=…` or `move ID to=…/by=…`. Transforms are parent-local, rotations XYZ degrees. Preserve node identity and avoid rebuilding an object to edit it. Agent tools stay scoped to the canvas; existing own-app Drive protections remain unchanged.

Active 3D SceneKit rendering and its update timer are capped at 30 FPS; idle sleep and export clocks remain separate. Tests: live-adjustment engine checks, canvas tool adapters, annotation-lifecycle/director integration, scene3 pure tests. `scripts/eval/run_canvas_live_eval.sh` is a single text-only synthetic AI edit evaluation; it never sends user screenshots or camera frames.

### Vercel AI Gateway and Jev (21 Nov 2026)

Settings → General → Keys (`JevKeysSettingsSection`: one row each for Gemini, OpenRouter and Vercel AI Gateway; a key pasted in the wrong row is refused) takes the person's own key. The gateway row takes a gateway key (`TeachyGatewayKeyStore`, saved only after a real Jev call succeeds; 401/402/403 get their own messages). It does two things. **Jev**: while a 3D drawing is live, a voice request that `SceneCanvasRoute` sent to `.external` and `adjustImmediately` didn't match goes to `SceneDirector.jevCanvasDecision` → `SceneJevRouter.decide` (1.5 s timeout) before any screenshot. Jev answers `control` (choice of zoom in/out, recenter, slower, faster, pause, resume, normal speed, none), `about_drawing` (noul) and `part` (choice over up to 60 labelled parts as `p0…`). Control ≥ 0.8 runs the matching `SceneLiveAdjustment` phrase locally; about ≥ 0.8 goes straight to `SceneDirector.refine` (part if ≥ 0.6). Anything else, no key, errors or timeouts keep the old path. Requests with external words (`SceneCanvasRoute.namesExternalTarget`) never reach Jev. Jev on the gateway is text-only, so no screenshots or Box. **Chat**: on the publik gate's "Use my own key" path, a gateway key wins over an OpenRouter key (`TeachyAIRouter.ownKeyEndpoint`, `gatewayModelOrder`: Gemini 2.5 Flash Lite for voice/coach/checks, Flash for scene/agent/plan/write). publik users are unchanged. An OpenRouter key (`sk-or-`) turns on Jev via `https://openrouter.ai/api/alpha/decisions` (model `~typesafe/jev-latest`) and also runs chat: it is kept in its own Keychain slot (`openrouter-jev`), `ownKeyEndpoint` reads it after the first-run `TeachyAPIKeyStore` key, and saving it (or a gateway key) calls `TeachyPublikSession.useOwnKey()`, which stores choice `own_key`. Since 2.4 the gate picks `publik` by itself with no pay screen, so this, the Account page's "Use my own key instead" and the 402 banner's "Use my own key" are the only ways onto a key (issue #9). Removing the last key falls back to publik (`ownKeyRemoved`). A Gemini key (`AIza`) does the same with Google's `gemini-decision-1` via `https://generativelanguage.googleapis.com/v1beta/decisions` (state sent as `input`, key in `x-goog-api-key`; slot `gemini-jev`). `TeachyJevProvider.forKey` picks the service; order is gateway, then Gemini, then OpenRouter. Tests: `scripts/tests/run_jev_tests.sh` (offline); `JEV_LIVE=1` with `AI_GATEWAY_API_KEY` makes three real calls and prints latency. Never print or log the key.

### Suggestions, next steps and redaction (23 Nov 2026)

- **Suggestions** (`Suggestions/`): once a day after 8 am, when Teachy is idle, `SuggestionCenter` asks the model (job `.plan`) for up to three things it could take off the person's plate, from memory, the journal, recent chats, connected services and open apps. `SuggestionPanelPresenter` shows them under the notch: collapsed "N things I can take off your plate" with Not now / See all, expanded cards (app, minutes, headline, outcome, the plan on hover) with Do it / Adjust / Nah. Do it starts a normal agent job with the approved plan; Adjust adds the person's change; Nah remembers the headline so it is not offered again. Every suggested job is told to leave results as drafts and never send, post, buy, delete or pay. State: `~/.teachy/suggestions/state.json`. Setting: Settings → Agents → Suggestions (on by default) and "Suggest things now" (posts `teachy.suggestions.offerNow`, so settings renders don't need the engine). Pure rules: `TeachySuggestion.swift`. Tests: `scripts/tests/run_suggestion_tests.sh`; shots: `scripts/tests/render_suggestion_shots.sh`.
- **Next steps** (`Core/NextSteps.swift`, `Core/NextStepChipsPanel.swift`): the voice model may add up to three `[NEXT: label]` tags; they show as buttons under the notch and a press asks Teachy that label. After a `[WRITE:]` inserted text, "Make it shorter" / "Make it warmer" rewrite what Teachy typed in place (`ScreenAwareWriter.rewriteLastWriting`: finds the text in the focused field, selects it, replaces it; if it was edited away, the new version goes on the clipboard). The row hides after 25 s or when the person talks again. Tests: `scripts/tests/run_next_step_tests.sh`.
- **redact_image** (`Agent/ImageRedactionTool.swift`): blurs, pixelates or blacks out faces (optionally keeping the largest), lines of text matching words, all text, or given boxes, using on-device Vision (text falls back from accurate to fast) and Core Image. Writes a new PNG to `~/.teachy/agents/output/`, never touching the original, and returns the result image for the agent to check. Policy: judged like `read_file` on its input. Job screenshots are now also saved there as files (`request-<job>-screen-N.jpg`, plus `request-<job>-circled.png` when the person circled something), with the paths in the job's first message. Tests: `scripts/tests/run_redaction_tests.sh`.

### Agent rail and projects

Home → Projects opens the workspace for named projects, agent jobs and saved drawings. The active project is captured when a user starts a job or drawing. Switching projects while it runs keeps the result in the originating project. The catalog lives in `~/.teachy/agents/projects.json`. Older jobs and drawings remain accessible when unassigned. Project membership organizes local history and does not grant filesystem access.

Each visible job gets a colored square at the right edge of the desktop. Hover shows the current step and plan progress. Click opens its detail card. Up to four agent jobs run concurrently. The main entry points are `AgentSideRail.swift`, `AgentJobPanelPresenter.swift`, `TeachyProjectsPage.swift` and `AgentProjectStore.swift`. Use `scripts/tests/run_agent_side_rail_tests.sh` for hover and selection, `scripts/tests/run_agents2_tests.sh` for agent models and persistence, and `scripts/tests/run_scene2_tests.sh` for drawing history.

The next feature discussed was **Teach by Demonstration**. The proposed first demo teaches a spreadsheet-to-3D-plot workflow, saves it in a project, then replays it against a sheet with reordered columns. This is a product proposal awaiting a build decision.
