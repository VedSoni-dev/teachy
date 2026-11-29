//
//  PublikGateView.swift
//  leanring-buddy
//
//  The notch panel's view of publik: the sign-in gate (first screen, before
//  anything else in Teachy), the 402 banner with publik's one top-up link
//  and a way onto the person's own key. The gate's words come from Publik.swift.
//

import SwiftUI

/// Draws whatever screen publik's gate is asking for and returns the pressed button.
struct PublikGateView: View {
    static let whySignInNote = "Teachy is free and open source, made by one person. Signing in is free, with no card, and it’s how Teachy gets counted as a real user in an open-source competition. Thank you for helping."

    @ObservedObject var gate: GateModel
    @ObservedObject private var session = TeachyPublikSession.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if session.isSwitchingAccount {
                Text("You’re logged out of Teachy. To use a different Publik account, sign out of Publik in your browser before signing in again.")
                    .font(DS.Fonts.caption)
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let screen = gate.screen {
                VStack(alignment: .leading, spacing: 10) {
                    TeachySetupStepHeader(headline: screen.title, explanation: screen.body)

                    // Teachy's own words under publik's sign-in screen (Publik.swift stays
                    // verbatim). People who stop here are not counted as Teachy users, so
                    // say plainly why signing in helps and that it costs nothing.
                    if screen.id == "sign_in" {
                        Text(Self.whySignInNote)
                            .font(DS.Fonts.caption)
                            .foregroundColor(DS.Colors.textSecondary)
                            .lineSpacing(1.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // publik's note is always about something it is waiting on the
                    // person for (finishing sign-in or a plan in the browser).
                    if let note = screen.note {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            TeachyStatusMark(kind: .needsYou)
                            Text(note)
                                .font(DS.Fonts.caption)
                                .foregroundColor(DS.Colors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                // publik's first button is the way forward; any other is a way round it.
                HStack(spacing: 6) {
                    ForEach(Array(screen.buttons.enumerated()), id: \.offset) { buttonIndex, button in
                        Button(button.label) {
                            gate.press(button.action)
                        }
                        .teachyButton(buttonIndex == 0 ? .primary : .quiet)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Connecting to publik…")
                        .font(DS.Fonts.body)
                        .foregroundColor(DS.Colors.textSecondary)
                }
                .padding(.vertical, 6)
            }
        }
    }
}

/// publik answered 402: its message plus exactly one publik link, and a way to
/// run on the person's own OpenRouter key instead.
struct PublikBillingBanner: View {
    var onUseOwnKey: () -> Void = {}
    @ObservedObject private var session = TeachyPublikSession.shared

    var body: some View {
        if let notice = session.billingNotice {
            HStack(alignment: .center, spacing: 10) {
                TeachyStatusMark(kind: .needsYou, sideLength: 16)

                Text(notice.message)
                    .font(DS.Fonts.body)
                    .foregroundColor(DS.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 12)

                if notice.topUpURL != nil {
                    Button("Add credit on publik") {
                        session.openTopUp()
                    }
                    .teachyLinkButton(color: DS.Colors.warningText)
                }

                Button("Use my own key", action: onUseOwnKey)
                    .teachyLinkButton()
            }
            .padding(.vertical, 11)
            .teachyGroup()
            // The same inset as the Home tab under it, so the two share one left edge.
            .padding(.horizontal, 6)
            .padding(.top, 6)
            .padding(.bottom, 10)
            .task {
                // Clears itself once credit lands.
                while !Task.isCancelled && session.billingNotice != nil {
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    await session.refreshWallet()
                }
            }
        }
    }
}
