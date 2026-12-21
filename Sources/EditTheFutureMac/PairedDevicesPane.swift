#if os(macOS)
import SwiftUI
import FutureRemote
import FutureUI

/// Settings › Paired Devices (docs/UI.md, 7): the devices this Mac borrows from, and pairing a new one.
struct PairedDevicesSettingsPane: View {
    @Bindable var devices: PairedDevices
    @State private var code = ""
    @State private var unpairing: PairedDevice?

    var body: some View {
        SettingsSection(title: "Events in plain language") {
            Text("This Mac can’t run Apple’s language model, but an iPhone 15 Pro or later can. Pair one, keep Edit The Future open on it, and type an event in your own words in the command bar, such as “extra $500 every payday from March”. The iPhone reads it, and you see what it read before anything changes.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 460, alignment: .leading)
        }

        SettingsSection(title: "Paired devices") {
            if devices.lenders.isEmpty {
                Text("None yet.").foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(devices.lenders) { device in row(device) }
                }
            }
            if let problem = devices.problem {
                Text(problem).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .confirmationDialog(unpairing.map { "Unpair \($0.peer.name)?" } ?? "", isPresented: isAskingToUnpair, presenting: unpairing) { device in
            Button("Unpair", role: .destructive) { devices.unpair(device) }
        } message: { device in
            Text("This Mac forgets \(device.peer.name)’s key and can’t borrow from it again until you pair them again.")
        }

        SettingsSection(title: "Pair a device") {
            pairingBox
                // Sized for its tallest step, so moving between steps doesn't shift the window.
                .frame(maxWidth: 460, minHeight: 150, alignment: .topLeading)
        }
    }

    private var isAskingToUnpair: Binding<Bool> {
        Binding(get: { unpairing != nil }, set: { if !$0 { unpairing = nil } })
    }

    private func row(_ device: PairedDevice) -> some View {
        let reachable = devices.isReachable(device)
        return HStack(spacing: 10) {
            Image(systemName: device.peer.platform == "iOS" ? "iphone" : "desktopcomputer")
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.peer.name)
                HStack(spacing: 5) {
                    Circle().fill(reachable ? Color.green : Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(reachable ? "On this network" : "Not seen on this network")
                    Text("· paired \(device.pairedAt.formatted(date: .abbreviated, time: .omitted))")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 320, alignment: .leading)
            .help(reachable ? "\(device.peer.name) is on this network, with Edit The Future open."
                  : "Open Edit The Future on \(device.peer.name), on the same Wi-Fi as this Mac, to use it.")
            Button("Unpair…") { unpairing = device }
                .help("Forget \(device.peer.name)’s key")
        }
    }

    @ViewBuilder private var pairingBox: some View {
        switch devices.pairing {
        case nil:
            VStack(alignment: .leading, spacing: 8) {
                Button("Pair a Device…") { devices.startPairing() }
                Text("This Mac looks for devices on the same network that are ready to pair. Both show a six-digit code to check, so nobody else can join in.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .looking(let found):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(found.isEmpty ? "Looking for devices ready to pair…" : "Ready to pair:")
                }
                ForEach(found, id: \.self) { device in
                    HStack(spacing: 10) {
                        Text(device.name).frame(width: 260, alignment: .leading)
                        Button("Pair") { devices.pair(with: device) }
                    }
                }
                Text("On the iPhone, open Edit The Future and choose Pair with a Mac. It shows here once it’s ready.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Cancel") { devices.cancelPairing() }
            }

        case .connecting(let name):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Pairing with \(name)…")
                }
                Button("Cancel") { devices.cancelPairing() }
            }

        case .enterCode(let name):
            VStack(alignment: .leading, spacing: 8) {
                Text("Type the six-digit code \(name) shows, and allow this Mac there.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    TextField("123456", text: $code)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.title3, design: .monospaced))
                        .frame(width: 120)
                        .onSubmit(submit)
                        .accessibilityLabel("Code shown on \(name)")
                    Button("Pair", action: submit)
                        .keyboardShortcut(.defaultAction)
                        .disabled(code.filter(\.isNumber).count != 6)
                    Button("Cancel") { devices.cancelPairing() }
                }
                Text("If the codes differ, choose Cancel: something else may be in the way.")
                    .font(.callout).foregroundStyle(.secondary)
            }

        case .failed(let why):
            VStack(alignment: .leading, spacing: 8) {
                Text(why).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Try Again") { devices.startPairing() }
                    Button("Close") { devices.cancelPairing() }
                }
            }

        case .paired(let name):
            VStack(alignment: .leading, spacing: 8) {
                Label("Paired with \(name).", systemImage: "checkmark.circle")
                Text("Type an event in your own words in the command bar to try it.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Done") { devices.cancelPairing() }
            }
        }
    }

    private func submit() {
        guard code.filter(\.isNumber).count == 6 else { return }
        devices.submit(code: code)
        code = ""
    }
}
#endif
