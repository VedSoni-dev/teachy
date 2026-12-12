//
//  ConnectSuggestionCenter.swift
//  leanring-buddy
//
//  Watches which app or site is in front and, when a connector would fit and
//  isn't added yet, drops a card from the notch: "Want to connect Teachy to
//  Linear?", a carousel of things Teachy could then do there, and Connect.
//  The rules (what fits, when to ask) are in ConnectSuggestion.swift.
//
//  Quiet by design: never while Teachy is talking, working, driving an app or
//  showing other suggestions; never twice within 10 minutes; only after the
//  person has stayed on the app or site for a few seconds. Browser tabs are read
//  only when the person already allowed Automation for that browser, so this
//  never makes macOS ask. Off with Settings → Privacy → Suggest connections.
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class ConnectSuggestionCenter {
    static let shared = ConnectSuggestionCenter()

    private static let historyKey = "teachy.connectSuggestions.history"
    private static let browserCheckInterval: TimeInterval = 3

    private let defaults: UserDefaults
    private var isTeachyBusy: () -> Bool = { true }
    private var openIntegrations: () -> Void = {}
    private var activationObserver: NSObjectProtocol?
    private var browserTimer: Timer?
    /// What's in front now and since when, so the card waits for the person to settle.
    private var candidate: (id: String, since: Date)?

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var history: ConnectSuggestionRules.History {
        get {
            guard let data = defaults.data(forKey: Self.historyKey),
                  let saved = try? JSONDecoder().decode(ConnectSuggestionRules.History.self, from: data) else { return .init() }
            return saved
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.historyKey) }
    }

    func start(isTeachyBusy: @escaping () -> Bool, openIntegrations: @escaping () -> Void) {
        guard activationObserver == nil else { return }
        self.isTeachyBusy = isTeachyBusy
        self.openIntegrations = openIntegrations
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.frontmostChanged() }
        }
        // Sites change inside one browser without an activation, so look again every few seconds.
        browserTimer = Timer.scheduledTimer(withTimeInterval: Self.browserCheckInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        frontmostChanged()
    }

    private func frontmostChanged() {
        candidate = nil
        check()
    }

    private func check() {
        guard TeachySettingsStorage.connectSuggestionsEnabled(defaults),
              !ConnectSuggestionPresenter.shared.isShowing, !isTeachyBusy(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        let bundleID = app.bundleIdentifier
        if BrowserActiveTabReader.frontmostIsSupportedBrowser {
            Task { [weak self] in
                let url = await BrowserActiveTabReader.activeTabURL(withoutPrompting: true)
                self?.consider(bundleID: bundleID, url: url)
            }
        } else {
            consider(bundleID: bundleID, url: nil)
        }
    }

    private func consider(bundleID: String?, url: URL?, now: Date = Date()) {
        guard let target = ConnectSuggestionRules.target(bundleID: bundleID, url: url),
              let entry = ConnectorCatalog.entries.first(where: { $0.id == target.connectorID }) else {
            candidate = nil
            return
        }
        if candidate?.id != target.connectorID { candidate = (target.connectorID, now) }
        guard let since = candidate?.since, now.timeIntervalSince(since) >= ConnectSuggestionRules.dwell else { return }
        // Loads the saved list on first use, so a connector added earlier counts.
        ConnectorCenter.shared.start()
        let alreadyAdded = ConnectorCatalog.isAdded(entry, serverURLs: ConnectorCenter.shared.remoteServerURLs)
        guard ConnectSuggestionRules.shouldOffer(target, history: history, alreadyAdded: alreadyAdded, now: now),
              !isTeachyBusy(), !SuggestionPanelPresenter.shared.isShowing, !DriveTakeoverMonitor.shared.isDriving
        else { return }
        var updated = history
        updated.lastShownAt = now
        history = updated
        ConnectSuggestionPresenter.shared.show(entry: entry, examples: target.examples)
    }

    // MARK: - Answers from the card

    func connect(_ entry: ConnectorCatalogEntry, model: ConnectSuggestionModel) {
        // A key-based service needs a key pasted, so the card can't finish it alone.
        guard entry.auth != .apiKey else {
            ConnectSuggestionPresenter.shared.close()
            openIntegrations()
            return
        }
        withAnimation(DS.Motion.standard) { model.phase = .connecting }
        Task {
            do {
                // "Try again" after a failed sign-in reuses the connector the first press saved.
                let id: String
                if let existing = Self.savedConnectorID(for: entry) {
                    id = existing
                    await ConnectorCenter.shared.signIn(id: existing)
                } else {
                    id = try await ConnectorCenter.shared.addFromCatalog(entry)
                }
                // The browser sign-in can take a while; wait for the answer, up to two minutes.
                let deadline = Date().addingTimeInterval(120)
                while Date() < deadline {
                    if Self.isSettled(ConnectorCenter.shared.state(for: id)) { break }
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
                let state = ConnectorCenter.shared.state(for: id)
                withAnimation(DS.Motion.standard) {
                    model.phase = state.isConnected ? .connected : .failed(Self.failureMessage(for: state, entry: entry))
                }
                if state.isConnected {
                    try? await Task.sleep(nanoseconds: 3_500_000_000)
                    ConnectSuggestionPresenter.shared.close()
                }
            } catch {
                withAnimation(DS.Motion.standard) { model.phase = .failed(error.localizedDescription) }
            }
        }
    }

    private static func savedConnectorID(for entry: ConnectorCatalogEntry) -> String? {
        let wanted = ConnectorCatalog.normalized(entry.url)
        return ConnectorCenter.shared.connectors.first { connector in
            if case .http(let url, _, _) = connector.transport { return ConnectorCatalog.normalized(url) == wanted }
            return false
        }?.id
    }

    /// Connected, or a definite no. "Needs sign-in" and "checking" are still on the way.
    private static func isSettled(_ state: McpConnectorState) -> Bool {
        switch state {
        case .connected, .failed, .tokenRejected: return true
        case .idle, .checking, .needsSignIn: return false
        }
    }

    private static func failureMessage(for state: McpConnectorState, entry: ConnectorCatalogEntry) -> String {
        switch state {
        case .needsSignIn, .checking, .idle: return "The \(entry.name) sign-in didn't finish. Try again, or connect it from Settings → Integrations."
        default: return state.summary
        }
    }

    func notNow(_ entry: ConnectorCatalogEntry) {
        var updated = history
        updated.snoozedAt[entry.id] = Date()
        history = updated
        ConnectSuggestionPresenter.shared.close()
    }

    func neverAsk(_ entry: ConnectorCatalogEntry) {
        var updated = history
        updated.neverAsk.insert(entry.id)
        history = updated
        ConnectSuggestionPresenter.shared.close()
    }
}

// MARK: - The card

@MainActor
final class ConnectSuggestionModel: ObservableObject {
    enum Phase: Equatable { case ask, connecting, connected, failed(String) }

    @Published var entry: ConnectorCatalogEntry?
    @Published var examples: [String] = []
    @Published var exampleIndex = 0
    @Published var phase: Phase = .ask
}

struct ConnectSuggestionView: View {
    @ObservedObject var model: ConnectSuggestionModel
    let onConnect: () -> Void
    let onNotNow: () -> Void
    let onNeverAsk: () -> Void

    /// The carousel turns on its own; hovering holds it still so it can be read.
    @State private var isHovering = false
    private let carouselTimer = Timer.publish(every: 2.8, on: .main, in: .common).autoconnect()

    var body: some View {
        if let entry = model.entry {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    Image(systemName: "link")
                        .foregroundStyle(DS.Colors.pointer)
                        .padding(.top, 2)
                    Text(ConnectSuggestionRules.title(for: entry.name))
                        .font(DS.Fonts.itemTitle)
                        .foregroundColor(DS.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(action: onNotNow) { Image(systemName: "xmark") }
                        .teachyIconButton(sideLength: 20)
                        .help("Not now")
                }

                switch model.phase {
                case .ask, .connecting: carousel
                case .connected: connectedNote(entry)
                case .failed(let message): failedNote(message)
                }

                buttons(entry)
            }
            .padding(.horizontal, DS.Spacing.lg)
            .padding(.top, DS.Spacing.md)
            .padding(.bottom, DS.Spacing.lg)
            .frame(width: ConnectSuggestionPresenter.width, alignment: .leading)
            .background(
                // The notch's own black shape, flush under it, so the notch looks like it grew.
                ClickyNotchShape(topCornerRadius: 0, bottomCornerRadius: 22).fill(Color.black)
            )
            .onHover { isHovering = $0 }
            .onReceive(carouselTimer) { _ in
                guard !isHovering, model.phase == .ask, model.examples.count > 1 else { return }
                withAnimation(DS.Motion.standard) {
                    model.exampleIndex = (model.exampleIndex + 1) % model.examples.count
                }
            }
        }
    }

    private var carousel: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("Then just ask:")
                .font(DS.Fonts.caption)
                .foregroundColor(DS.Colors.textTertiary)
            ZStack(alignment: .leading) {
                ForEach(Array(model.examples.enumerated()), id: \.offset) { index, example in
                    if index == model.exampleIndex {
                        Text(example)
                            .font(DS.Fonts.bodyEmphasized)
                            .foregroundColor(DS.Colors.textPrimary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .padding(.horizontal, DS.Spacing.md)
            .padding(.vertical, DS.Spacing.sm)
            .teachyWell()
            .clipped()

            if model.examples.count > 1 {
                HStack(spacing: 5) {
                    ForEach(model.examples.indices, id: \.self) { index in
                        Circle()
                            .fill(index == model.exampleIndex ? DS.Colors.pointer : DS.Colors.textTertiary.opacity(0.5))
                            .frame(width: 5, height: 5)
                            .onTapGesture {
                                withAnimation(DS.Motion.standard) { model.exampleIndex = index }
                            }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func connectedNote(_ entry: ConnectorCatalogEntry) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            TeachyStatusMark(kind: .done)
            Text("Connected. Hold control + option and try \(model.examples.first ?? "asking about \(entry.name)").")
                .font(DS.Fonts.body)
                .foregroundColor(DS.Colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func failedNote(_ message: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            TeachyStatusMark(kind: .failed)
            Text(message)
                .font(DS.Fonts.caption)
                .foregroundColor(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func buttons(_ entry: ConnectorCatalogEntry) -> some View {
        switch model.phase {
        case .ask:
            HStack(spacing: DS.Spacing.sm) {
                Button(entry.auth == .apiKey ? "Set up" : "Connect", action: onConnect)
                    .teachyButton(.primary, isFullWidth: true)
                Button("Not now", action: onNotNow)
                    .teachyButton(.secondary, isFullWidth: true)
            }
            Button("Don't ask about \(entry.name)", action: onNeverAsk)
                .teachyLinkButton(color: DS.Colors.textTertiary, font: DS.Fonts.caption)
                .frame(maxWidth: .infinity)
        case .connecting:
            HStack(spacing: DS.Spacing.sm) {
                ProgressView().controlSize(.small)
                Text(entry.auth == .oauth ? "Finish signing in in your browser…" : "Connecting…")
                    .font(DS.Fonts.caption)
                    .foregroundColor(DS.Colors.textSecondary)
            }
        case .connected:
            EmptyView()
        case .failed:
            HStack(spacing: DS.Spacing.sm) {
                Button("Try again", action: onConnect)
                    .teachyButton(.primary, isFullWidth: true)
                Button("Close", action: onNotNow)
                    .teachyButton(.secondary, isFullWidth: true)
            }
        }
    }
}

/// Never takes focus, so the person's app stays in front and keeps their typing.
private final class ConnectSuggestionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class ConnectSuggestionPresenter {
    static let shared = ConnectSuggestionPresenter()
    static let width: CGFloat = 340

    private let model = ConnectSuggestionModel()
    private var panel: ConnectSuggestionPanel?
    private var hostingView: NSHostingView<ConnectSuggestionView>?
    private var resizeObserver: NSObjectProtocol?

    var isShowing: Bool { panel?.isVisible ?? false }

    func show(entry: ConnectorCatalogEntry, examples: [String]) {
        model.entry = entry
        model.examples = examples
        model.exampleIndex = 0
        model.phase = .ask

        let panel = self.panel ?? makePanel()
        self.panel = panel
        if hostingView == nil {
            let view = ConnectSuggestionView(
                model: model,
                onConnect: { [weak self] in
                    guard let self, let entry = self.model.entry else { return }
                    ConnectSuggestionCenter.shared.connect(entry, model: self.model)
                },
                onNotNow: { [weak self] in
                    guard let self, let entry = self.model.entry else { return }
                    // After a finished or failed connect, closing isn't a "not now".
                    if self.model.phase == .ask { ConnectSuggestionCenter.shared.notNow(entry) } else { self.close() }
                },
                onNeverAsk: { [weak self] in
                    guard let self, let entry = self.model.entry else { return }
                    ConnectSuggestionCenter.shared.neverAsk(entry)
                }
            )
            let hosting = NSHostingView(rootView: view)
            hosting.sizingOptions = [.intrinsicContentSize]
            hosting.postsFrameChangedNotifications = true
            hostingView = hosting
            panel.contentView = hosting
            resizeObserver = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: hosting, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.fitToContent() }
            }
        }
        fitToContent()
        // Grow down out of the notch: start squashed against it, then open.
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        DS.Haptics.stateChanged()
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in panel.orderOut(nil) }
        })
    }

    private func fitToContent() {
        guard let panel, let hostingView else { return }
        let size = hostingView.fittingSize
        // Flush with the notch (no gap), so the card reads as the notch growing.
        guard size.width > 0, size.height > 0,
              let frame = AgentNotchLayout.frame(for: size, offset: -AgentNotchLayout.gapUnderNotch)
        else { return }
        panel.setFrame(frame, display: true, animate: false)
    }

    private func makePanel() -> ConnectSuggestionPanel {
        let panel = ConnectSuggestionPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}
