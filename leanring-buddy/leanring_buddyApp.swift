//
//  leanring_buddyApp.swift
//  leanring-buddy
//
//  Dock + menu bar companion app. Lives in the dock with a status item
//  in the menu bar. The notch panel at the top center of the screen is the
//  primary UI — clicking the menu bar icon or dock icon toggles it.
//

import ServiceManagement
import SwiftUI
import Sparkle

@main
struct leanring_buddyApp: App {
    @NSApplicationDelegateAdaptor(CompanionAppDelegate.self) var appDelegate

    var body: some Scene {
        // The app lives in the dock + menu bar. The empty Settings scene satisfies
        // SwiftUI's requirement for at least one scene; clicking Settings… in the
        // app menu shows an empty window (no-op since preferences live in the panel).
        Settings {
            EmptyView()
        }
    }
}

/// Manages the companion lifecycle: creates the menu bar panel and starts
/// the companion voice pipeline on launch.
@MainActor
final class CompanionAppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarPanelManager: MenuBarPanelManager?
    private var notchManager: NotchWindowManager?
    private let companionManager = CompanionManager()

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Force regular activation policy so the app appears in the dock.
        // SwiftUI's @main with only a Settings scene defaults to .accessory
        // (menu bar only), which ignores LSUIElement=false in Info.plist.
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Debug: TEACHY_SCENE_DEMO=<sample> shows only a drawing-engine demo, then quits.
        if SceneDemo.runFromEnvironmentIfRequested() { return }

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        print("🎯 Teachy: Starting…")
        print("🎯 Teachy: Version \(version)")

        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 0])

        // Sign in with publik runs before any Teachy screen. PUBLIK_SELF_TEST=1
        // makes it print its self-test line and exit here.
        TeachyPublikSession.shared.onLogOut = { [weak self] in
            self?.companionManager.cancelAIForAccountChange()
            VoiceModeController.shared.setAlwaysOn(false)
            SceneDirector.shared.stop()
            AgentJobCenter.shared.stopAll()
            LocalSpeechSynthesizer.stopAllPlayback()
            self?.notchManager?.show()
            self?.notchManager?.expand()
        }
        TeachyPublikSession.shared.start()

        ClickyAnalytics.configure()
        ClickyAnalytics.trackAppOpened()

        // Register saved-drawing playback before Home can offer Replay.
        // The director would otherwise stay lazy until the first new AI drawing.
        SceneDirector.shared.currentProjectID = { AgentProjectStore.shared.activeProjectID }

        notchManager = NotchWindowManager(companionManager: companionManager)
        menuBarPanelManager = MenuBarPanelManager(
            companionManager: companionManager,
            notchManager: notchManager!
        )
        companionManager.start()
        // Saved chats: compacts long ones, titles new ones and keeps the day-by-day journal.
        ChatMemoryKeeper.shared.start()
        // Fn+Control dictation: waits for the publik gate and for the Accessibility
        // and Microphone permissions before it listens for the hotkey.
        DictationController.shared.startWhenReady()
        // Listens for the Chrome extension helper so agent jobs can work in the browser.
        BrowserBridge.shared.start()
        // Install the browser helper opens Terminal and asks Teachy to talk the person through it.
        BrowserBridge.shared.askTeachy = { [weak self] request in
            self?.companionManager.submitSyntheticCompanionRequest(request)
        }
        // Scheduled routines run as agent jobs while the app is open.
        RoutineScheduler.shared.start(using: companionManager.backgroundAgentManager)
        // Once a day: a few things Teachy could take off the person's plate, from the notch.
        SuggestionCenter.shared.start(backgroundAgentManager: companionManager.backgroundAgentManager) { [weak self] in
            guard let self else { return true }
            return self.companionManager.voiceState != .idle || !AgentJobCenter.shared.activeJobs.isEmpty
        }
        // "Want to connect Teachy to Linear?" from the notch, when a connector fits what's in front.
        ConnectSuggestionCenter.shared.start(
            isTeachyBusy: { [weak self] in
                guard let self else { return true }
                return !TeachyPublikSession.shared.isReady
                    || !self.companionManager.hasCompletedOnboarding
                    || self.companionManager.voiceState != .idle
                    || !AgentJobCenter.shared.activeJobs.isEmpty
                    || self.notchManager?.isExpanded == true
            },
            openIntegrations: { [weak self] in self?.notchManager?.openSettings(.integrations) }
        )
        // The chat window: full conversation history, a composer and file drops (Control+Command+A).
        ChatWindowController.shared.accentColor = companionManager.selectedCursorColor.displayColor
        ChatWindowController.shared.install(onSubmit: { [weak self] text in
            self?.companionManager.submitSyntheticCompanionRequest(text)
        })
        ChatWindowController.shared.onOpenSettings = { [weak self] in
            guard let self else { return }
            self.notchManager?.collapse()
            TeachySettingsWindowController.shared.show(companionManager: self.companionManager)
        }
        TeachyUIExtras.start()
        // Press Control three times for hands-free (always-on) voice.
        VoiceModeController.shared.installHotkey()
        TextBoxController.shared.onSubmit = { [weak self] text in
            self?.companionManager.submitSyntheticCompanionRequest(text)
        }

        // Show the notch on launch so the user sees it right away
        notchManager?.show()

        registerAsLoginItemIfNeeded()
        TeachySoftwareUpdater.shared.start()
        if let notchManager {
            TeachyAnnouncementController.shared.start(companionManager: companionManager, notchManager: notchManager)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        companionManager.stop()
    }

    /// Called when the user clicks the dock icon while the app is running.
    /// Toggles the notch expansion.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        notchManager?.toggleExpanded()
        return true
    }

    /// `teachy://` links (the scheme stays registered in Info.plist). Skill links
    /// stage a skill install; any other link is treated as "show me Teachy".
    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme?.lowercased() == "teachy" }) else { return }
        // teachy://demo/… scripted recordings (off unless enabled in defaults).
        let demoURLs = urls.filter { TeachyDemoDriver.handle($0, companionManager: companionManager) }
        if demoURLs.count == urls.count { return }
        // teachy://skill?url=https://… from the Skill Market's Get button: fetch the file and
        // show it in the Skills Library, where the person confirms before it is added.
        if let skillFileURL = urls.lazy.compactMap(SkillInstallLink.skillFileURL(from:)).first {
            SkillsLibraryWindowController.shared.show()
            Task { await SkillStore.shared.stageInstall(fromLink: skillFileURL) }
            return
        }
        notchManager?.selectedTab = .home
        notchManager?.show()
        notchManager?.expand()
    }

    /// Registers the app as a login item so it launches automatically on
    /// startup. Uses SMAppService which shows the app in System Settings >
    /// General > Login Items, letting the user toggle it off if they want.
    private func registerAsLoginItemIfNeeded() {
        let loginItemService = SMAppService.mainApp
        if loginItemService.status != .enabled {
            do {
                try loginItemService.register()
                print("🎯 Teachy: Registered as login item")
            } catch {
                print("⚠️ Teachy: Failed to register as login item: \(error)")
            }
        }
    }
}
