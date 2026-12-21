import SwiftUI
import FutureRemote
import FutureUI

/// "Lend to Mac" (docs/UI.md, 9): a full-screen state that keeps the phone awake while it serves a
/// paired Mac, made for StandBy on a charger. It pairs new Macs too, showing the six-digit code with
/// Allow and Don't Allow, and lists the Macs paired with it, to forget.
struct LendingView: View {
    @Bindable var lending: Lending
    let close: () -> Void
    @State private var forgetting: PairedDevice?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    hero
                    if let request = lending.pairingRequest {
                        PairingCodeCard(request: request, respond: lending.respond(allow:))
                    }
                    if let status = lending.status {
                        Text(status).futureFont(14).foregroundStyle(Theme.secondary)
                    }
                    if !lending.offers.isEmpty { pairing }
                    if !lending.paired.isEmpty { macs }
                    if !lending.calls.isEmpty { calls }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.panel)
            .navigationTitle("Lend to Mac")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
            }
            .confirmationDialog("Forget \(forgetting?.peer.name ?? "this Mac")?",
                                isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }),
                                titleVisibility: .visible) {
                Button("Forget", role: .destructive) {
                    if let forgetting { lending.unpair(forgetting) }
                }
            } message: {
                Text("It won’t be able to borrow from this iPhone until you pair them again.")
            }
        }
        .foregroundStyle(Theme.text)
        .futureAppearance()
        .onAppear { lending.keepsAwake = true }
        .onDisappear {
            lending.keepsAwake = false
            lending.cancelPairing()
        }
    }

    // MARK: Parts

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: lending.isListening ? "desktopcomputer.and.arrow.down" : "desktopcomputer")
                .futureFont(44, weight: .light)
                .foregroundStyle(lending.isListening ? Theme.success : Theme.secondary)
                .accessibilityHidden(true)
            if let why = lending.reader.unavailable {
                Text("Nothing to lend").futureFont(24, weight: .semibold)
                Text(why).futureFont(15).foregroundStyle(Theme.secondary)
                Text("Your Mac needs an iPhone with Apple Intelligence to read events typed in plain language.")
                    .futureFont(15).foregroundStyle(Theme.secondary)
            } else if lending.isListening, !lending.paired.isEmpty {
                Text("Lending").futureFont(24, weight: .semibold)
                Text("\(lending.paired.map(\.peer.name).joined(separator: ", ")) can read plain language with \(lending.reader.name) on this iPhone. Keep this screen open; on a charger it works in StandBy.")
                    .futureFont(15).foregroundStyle(Theme.secondary)
            } else {
                Text("Pair with a Mac").futureFont(24, weight: .semibold)
                Text("A Mac without Apple Intelligence, such as one with an Intel chip, can borrow this iPhone to read events typed in plain language, using \(lending.reader.name).")
                    .futureFont(15).foregroundStyle(Theme.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var pairing: some View {
        VStack(alignment: .leading, spacing: 10) {
            if lending.isPairing {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Waiting for a Mac…").futureFont(16, weight: .medium)
                    Spacer()
                    Button("Stop") { lending.cancelPairing() }
                }
                Text("On the Mac, open Edit The Future’s Settings › Paired Devices and choose Pair a Device. Both must be on the same network.")
                    .futureFont(13).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Button {
                    lending.beginPairing()
                } label: {
                    Label(lending.paired.isEmpty ? "Pair with a Mac" : "Pair Another Mac", systemImage: "link")
                        .futureFont(16, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.proposal.opacity(0.85))
                .foregroundStyle(Theme.onAccent)
            }
        }
    }

    private var macs: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Paired Macs").futureFont(13, weight: .semibold).foregroundStyle(Theme.secondary)
            ForEach(lending.paired) { device in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(device.peer.name).futureFont(16)
                        Text("Paired \(device.pairedAt.formatted(date: .abbreviated, time: .omitted)) · borrows \(device.lends.map(\.title).sorted().joined(separator: ", ").lowercased())")
                            .futureFont(12).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Button("Forget…", role: .destructive) { forgetting = device }
                        .buttonStyle(.borderless)
                }
                .padding(12)
                .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var calls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Read for your Mac").futureFont(13, weight: .semibold).foregroundStyle(Theme.secondary)
            ForEach(lending.calls) { call in
                VStack(alignment: .leading, spacing: 3) {
                    Text("“\(call.text)”").futureFont(15)
                    Text(call.answer ?? "Reading…")
                        .futureFont(12)
                        .foregroundStyle(call.failed ? Theme.error : Theme.secondary)
                    Text("\(call.device), \(call.at.formatted(date: .omitted, time: .shortened))")
                        .futureFont(11).foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}

/// The six-digit code a Mac asking to pair shows too, with Allow and Don't Allow.
struct PairingCodeCard: View {
    let request: Lending.PairingRequest
    let respond: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("“\(request.device)” wants to pair").futureFont(17, weight: .semibold)
            Text(spaced(request.code))
                .futureFont(44, weight: .semibold, design: .monospaced)
                .foregroundStyle(Theme.text)
                .accessibilityLabel("Code \(request.code.map(String.init).joined(separator: " "))")
            Text("Type this code on the Mac. Allow only if the Mac shows that it’s asking, and you meant to pair it.")
                .futureFont(13).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button { respond(false) } label: {
                    Text("Don’t Allow").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Button { respond(true) } label: {
                    Text("Allow").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.proposal.opacity(0.85))
                .foregroundStyle(Theme.onAccent)
            }
            .futureFont(16, weight: .semibold)
        }
        .padding(16)
        .background(Theme.proposal.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.proposal.opacity(0.4)))
    }

    /// "482 913"
    private func spaced(_ code: String) -> String {
        guard code.count == 6 else { return code }
        return String(code.prefix(3)) + " " + String(code.suffix(3))
    }
}
