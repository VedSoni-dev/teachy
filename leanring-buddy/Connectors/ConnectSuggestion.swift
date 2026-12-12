//
//  ConnectSuggestion.swift
//  leanring-buddy
//
//  "Want to connect Teachy to Linear?" When the person is in an app or on a site
//  Teachy has a connector for, and it isn't connected yet, a small card drops
//  from the notch with a carousel of things Teachy could then do there, and one
//  Connect button. Connect goes through the normal catalog path
//  (`ConnectorCenter.addFromCatalog`), so it is the same as pressing Add in
//  Settings → Integrations.
//
//  This file is the pure part: which connector fits the frontmost app or browser
//  tab, the example asks for each, and when Teachy may ask (never twice in a row,
//  "Not now" waits a week, "Don't ask again" is forever). `ConnectSuggestionCenter`
//  does the watching and the panel. Nothing here touches the network.
//
//  Only connectors in `ConnectorCatalog` that can connect in one click are listed.
//  Google Calendar and Gmail have official MCP servers
//  (calendarmcp.googleapis.com, gmailmcp.googleapis.com) but need a pre-registered
//  Google OAuth client, which `McpOAuth` doesn't support yet; add them here when it does.
//

import Foundation

nonisolated struct ConnectSuggestionTarget: Equatable, Sendable {
    /// A `ConnectorCatalogEntry.id`.
    let connectorID: String
    /// Mac apps that mean "they're using this service".
    let bundleIDs: [String]
    /// Sites that mean the same, matched on the host and its subdomains.
    let hosts: [String]
    /// What Teachy can do once it's connected, said the way a person would ask.
    let examples: [String]
}

nonisolated enum ConnectSuggestionRules {
    static let targets: [ConnectSuggestionTarget] = [
        .init(connectorID: "linear", bundleIDs: ["com.linear"], hosts: ["linear.app"],
              examples: ["\u{201C}File a bug for the login crash\u{201D}", "\u{201C}What's on my plate this cycle?\u{201D}", "\u{201C}Move ENG-142 to In Review\u{201D}"]),
        .init(connectorID: "notion", bundleIDs: ["notion.id", "notion.mail.id", "com.notion.calendar"], hosts: ["notion.so", "notion.site", "notion.com"],
              examples: ["\u{201C}Turn these notes into a Notion page\u{201D}", "\u{201C}Find the Q3 roadmap doc\u{201D}", "\u{201C}Add a row to my reading list\u{201D}"]),
        .init(connectorID: "github", bundleIDs: ["com.github.GitHubClient"], hosts: ["github.com"],
              examples: ["\u{201C}Summarize my open pull requests\u{201D}", "\u{201C}Open an issue for this bug\u{201D}", "\u{201C}What changed in the last release?\u{201D}"]),
        .init(connectorID: "atlassian", bundleIDs: [], hosts: ["atlassian.net"],
              examples: ["\u{201C}Create a Jira ticket for this\u{201D}", "\u{201C}What's assigned to me this sprint?\u{201D}", "\u{201C}Find the onboarding page in Confluence\u{201D}"]),
        .init(connectorID: "asana", bundleIDs: ["com.electron.asana"], hosts: ["app.asana.com"],
              examples: ["\u{201C}Add a task to follow up Friday\u{201D}", "\u{201C}What's due this week?\u{201D}", "\u{201C}Mark the launch checklist done\u{201D}"]),
        .init(connectorID: "monday", bundleIDs: ["com.monday.desktop"], hosts: ["monday.com"],
              examples: ["\u{201C}Add an item to the Marketing board\u{201D}", "\u{201C}What's stuck on my boards?\u{201D}"]),
        .init(connectorID: "airtable", bundleIDs: [], hosts: ["airtable.com"],
              examples: ["\u{201C}Add this lead to my CRM base\u{201D}", "\u{201C}How many orders came in today?\u{201D}"]),
        .init(connectorID: "sentry", bundleIDs: [], hosts: ["sentry.io"],
              examples: ["\u{201C}What's the top error right now?\u{201D}", "\u{201C}Why is checkout failing?\u{201D}"]),
        .init(connectorID: "vercel", bundleIDs: [], hosts: ["vercel.com"],
              examples: ["\u{201C}Did my last deploy work?\u{201D}", "\u{201C}Show the build logs for main\u{201D}"]),
        .init(connectorID: "supabase", bundleIDs: [], hosts: ["supabase.com"],
              examples: ["\u{201C}How many users signed up today?\u{201D}", "\u{201C}Show me the profiles table\u{201D}"]),
        .init(connectorID: "neon", bundleIDs: [], hosts: ["console.neon.tech"],
              examples: ["\u{201C}Make a branch of my database\u{201D}", "\u{201C}Run this query on prod\u{201D}"]),
        .init(connectorID: "cloudflare", bundleIDs: [], hosts: ["dash.cloudflare.com"],
              examples: ["\u{201C}List my Workers\u{201D}", "\u{201C}What's in my KV namespace?\u{201D}"]),
        .init(connectorID: "posthog", bundleIDs: [], hosts: ["posthog.com"],
              examples: ["\u{201C}How many people used the new feature?\u{201D}", "\u{201C}Turn on the beta flag for me\u{201D}"]),
        .init(connectorID: "stripe", bundleIDs: [], hosts: ["dashboard.stripe.com"],
              examples: ["\u{201C}How much did we make this week?\u{201D}", "\u{201C}Find the customer who emailed\u{201D}", "\u{201C}Draft an invoice for Acme\u{201D}"]),
        .init(connectorID: "paypal", bundleIDs: [], hosts: ["paypal.com"],
              examples: ["\u{201C}Draft an invoice for $200\u{201D}", "\u{201C}Show my recent payments\u{201D}"]),
        .init(connectorID: "square", bundleIDs: [], hosts: ["squareup.com"],
              examples: ["\u{201C}What sold best today?\u{201D}", "\u{201C}Add a new item to my catalog\u{201D}"]),
        .init(connectorID: "intercom", bundleIDs: [], hosts: ["app.intercom.com"],
              examples: ["\u{201C}Which conversations need a reply?\u{201D}", "\u{201C}Find everything from this customer\u{201D}"]),
        .init(connectorID: "canva", bundleIDs: ["com.canva.CanvaDesktop"], hosts: ["canva.com"],
              examples: ["\u{201C}Find my pitch deck design\u{201D}", "\u{201C}Make an Instagram post for the launch\u{201D}"]),
        .init(connectorID: "webflow", bundleIDs: [], hosts: ["webflow.com"],
              examples: ["\u{201C}Add a new blog post to the CMS\u{201D}", "\u{201C}Which pages did I change last?\u{201D}"]),
        .init(connectorID: "granola", bundleIDs: ["com.granola.app"], hosts: ["granola.ai"],
              examples: ["\u{201C}What did we decide in yesterday's standup?\u{201D}", "\u{201C}Send me the action items from my last call\u{201D}"]),
        .init(connectorID: "huggingface", bundleIDs: [], hosts: ["huggingface.co"],
              examples: ["\u{201C}Find a small model for speech-to-text\u{201D}", "\u{201C}What's trending on Spaces?\u{201D}"]),
    ]

    /// Wait at least this long between two cards, whatever they're for.
    static let cooldown: TimeInterval = 10 * 60
    /// "Not now" on a service waits this long before asking about it again.
    static let snooze: TimeInterval = 7 * 24 * 3600
    /// The person has to stay on the app or site this long before the card shows.
    static let dwell: TimeInterval = 4

    /// The connector that fits what's in front, if any. A browser tab is checked first,
    /// since a browser's own bundle ID says nothing about the site.
    static func target(bundleID: String?, url: URL?, targets: [ConnectSuggestionTarget] = targets) -> ConnectSuggestionTarget? {
        if let host = url?.host?.lowercased() {
            if let match = targets.first(where: { $0.hosts.contains { matches(host: host, site: $0) } }) {
                return match
            }
        }
        guard let bundleID, !bundleID.isEmpty else { return nil }
        return targets.first { $0.bundleIDs.contains(bundleID) }
    }

    /// `app.linear.app` and `linear.app` match `linear.app`; `notlinear.app` doesn't.
    static func matches(host: String, site: String) -> Bool {
        host == site || host.hasSuffix("." + site)
    }

    /// What Teachy remembers about past cards. Stored as JSON in UserDefaults.
    struct History: Codable, Equatable, Sendable {
        var lastShownAt: Date?
        /// connectorID → when "Not now" was pressed.
        var snoozedAt: [String: Date] = [:]
        /// "Don't ask again" for these.
        var neverAsk: Set<String> = []
    }

    static func shouldOffer(
        _ target: ConnectSuggestionTarget,
        history: History,
        alreadyAdded: Bool,
        now: Date
    ) -> Bool {
        if alreadyAdded || history.neverAsk.contains(target.connectorID) { return false }
        if let last = history.lastShownAt, now.timeIntervalSince(last) < cooldown { return false }
        if let snoozed = history.snoozedAt[target.connectorID], now.timeIntervalSince(snoozed) < snooze { return false }
        return true
    }

    /// The card's title: "Want to connect Teachy to Linear?"
    static func title(for name: String) -> String {
        "Want to connect Teachy to \(name)?"
    }

    /// Every target must point at a catalog entry that exists; a test holds this.
    static func unknownConnectorIDs(catalogIDs: Set<String>, targets: [ConnectSuggestionTarget] = targets) -> [String] {
        targets.map(\.connectorID).filter { !catalogIDs.contains($0) }
    }
}
