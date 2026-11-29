// Offline checks for ConnectSuggestionRules: what fits, and when Teachy may ask.
import Foundation

var failures = 0
func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if condition() { print("PASS: \(message)") } else { failures += 1; print("FAIL: \(message)") }
}

typealias Rules = ConnectSuggestionRules
let now = Date(timeIntervalSince1970: 2_000_000_000)

// Matching
expect(Rules.target(bundleID: "com.google.Chrome", url: URL(string: "https://linear.app/acme/issue/ENG-1"))?.connectorID == "linear", "a Linear tab in Chrome")
expect(Rules.target(bundleID: "com.google.Chrome", url: URL(string: "https://acme.atlassian.net/jira"))?.connectorID == "atlassian", "a subdomain matches")
expect(Rules.target(bundleID: "com.google.Chrome", url: URL(string: "https://notlinear.app/"))?.connectorID == nil, "a lookalike host doesn't match")
expect(Rules.target(bundleID: "com.linear", url: nil)?.connectorID == "linear", "the Linear Mac app")
expect(Rules.target(bundleID: "com.apple.Safari", url: URL(string: "https://example.com"))?.connectorID == nil, "an unrelated site")
expect(Rules.target(bundleID: "notion.id", url: URL(string: "https://github.com/x"))?.connectorID == "github", "a tab wins over the app's bundle id")
expect(Rules.target(bundleID: nil, url: nil) == nil, "nothing in front")

// When to ask
let linear = Rules.target(bundleID: "com.linear", url: nil)!
var history = Rules.History()
expect(Rules.shouldOffer(linear, history: history, alreadyAdded: false, now: now), "first time: ask")
expect(!Rules.shouldOffer(linear, history: history, alreadyAdded: true, now: now), "already connected: don't ask")
history.lastShownAt = now.addingTimeInterval(-60)
expect(!Rules.shouldOffer(linear, history: history, alreadyAdded: false, now: now), "a card a minute ago: wait")
history.lastShownAt = now.addingTimeInterval(-Rules.cooldown - 1)
expect(Rules.shouldOffer(linear, history: history, alreadyAdded: false, now: now), "after the cooldown: ask again")
history.snoozedAt["linear"] = now.addingTimeInterval(-24 * 3600)
expect(!Rules.shouldOffer(linear, history: history, alreadyAdded: false, now: now), "Not now a day ago: wait")
history.snoozedAt["linear"] = now.addingTimeInterval(-Rules.snooze - 1)
expect(Rules.shouldOffer(linear, history: history, alreadyAdded: false, now: now), "Not now over a week ago: ask")
history.neverAsk.insert("linear")
expect(!Rules.shouldOffer(linear, history: history, alreadyAdded: false, now: now), "Don't ask again: never")

// History survives a save
let saved = try! JSONEncoder().encode(history)
expect((try? JSONDecoder().decode(Rules.History.self, from: saved)) == history, "history round-trips through JSON")

// Every target is a real catalog connector with examples, and no site is claimed twice
let catalogText = (try? String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)) ?? ""
let idPattern = try! NSRegularExpression(pattern: #""id": "([a-z0-9-]+)""#)
let catalogIDs = Set(idPattern.matches(in: catalogText, range: NSRange(catalogText.startIndex..., in: catalogText)).compactMap {
    Range($0.range(at: 1), in: catalogText).map { String(catalogText[$0]) }
})
expect(catalogIDs.count > 10, "read the catalog's ids")
expect(Rules.unknownConnectorIDs(catalogIDs: catalogIDs).isEmpty, "every target is in the catalog: \(Rules.unknownConnectorIDs(catalogIDs: catalogIDs))")
expect(Rules.targets.allSatisfy { !$0.examples.isEmpty && (!$0.hosts.isEmpty || !$0.bundleIDs.isEmpty) }, "every target has examples and something to match")
let allHosts = Rules.targets.flatMap(\.hosts)
expect(Set(allHosts).count == allHosts.count, "no site belongs to two connectors")
expect(Rules.title(for: "Linear") == "Want to connect Teachy to Linear?", "the card's title")

if failures > 0 { print("\(failures) FAILED"); exit(1) }
print("ALL CONNECT SUGGESTION TESTS PASSED")
