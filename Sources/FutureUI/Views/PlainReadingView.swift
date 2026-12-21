import SwiftUI
import FutureKit

/// What a paired device read typed text as, above the command bar (docs/UI.md, 4): asking,
/// then the event that would be added with Add and Cancel, or why it can't be. Nothing changes
/// until Add, or Return in the command bar.
struct PlainReadingView: View {
    let reading: PlainReading
    let add: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .futureFont(12)
                .foregroundStyle(isFailure ? Theme.error : Theme.proposal)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                switch reading.stage {
                case .asking:
                    Text(Self.asking + " “\(reading.text)”…")
                        .futureFont(12).foregroundStyle(Theme.secondary)
                case .ready(let summary, let explanation):
                    Text(summary).futureFont(13, weight: .medium)
                    Text(note(explanation)).futureFont(11).foregroundStyle(Theme.secondary)
                case .failed(let why):
                    Text(why).futureFont(12).foregroundStyle(Theme.error)
                }
            }
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if case .asking = reading.stage { ProgressView().controlSize(.small) }
            Button(reading.canAdd ? "Cancel" : "Close", action: dismiss)
                .futureFont(12)
                .help(reading.canAdd ? "Add nothing (Esc)" : "Close this (Esc)")
            if reading.canAdd {
                Button("Add", action: add)
                    .futureFont(12)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.proposal.opacity(0.85))
                    .foregroundStyle(Theme.onAccent)
                    .help("Add this event (Return)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reading of typed text")
    }

    private var isFailure: Bool {
        if case .failed = reading.stage { return true }
        return false
    }

    private var symbol: String {
        switch reading.stage {
        case .asking: return "iphone.radiowaves.left.and.right"
        case .ready: return "text.bubble"
        case .failed: return "exclamationmark.triangle"
        }
    }

    #if os(iOS)
    /// The iPhone reads with its own model (docs/DESIGN.md, 7); the Mac asks a paired device.
    static let asking = "Reading"
    static let readHere = "Read on this iPhone"
    #else
    static let asking = "Asking a paired device to read"
    static let readHere = "Read by a paired device"
    #endif

    /// "Read by Ann's iPhone: every payday is read as every month."
    private func note(_ explanation: String?) -> String {
        let by = reading.readBy.map { "Read by \($0)" } ?? Self.readHere
        guard let explanation, !explanation.isEmpty else { return by + ". Nothing changes until you add it." }
        return by + ": " + explanation
    }
}
