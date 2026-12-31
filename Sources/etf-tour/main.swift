#if os(macOS)
import AppKit

// Draws the README's pictures from the real panel, off the screen, as folders of PNG frames:
// swift run -c release etf-tour <folder> [scene…]. scripts/make-tour.sh runs it and makes the GIFs.

let arguments = CommandLine.arguments.dropFirst()
guard let path = arguments.first else {
    print("usage: etf-tour <folder> [scene…]")
    exit(2)
}
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let wanted = Set(arguments.dropFirst())
    let unknown = wanted.subtracting(Scenes.all.map(\.name))
    guard unknown.isEmpty else {
        print("No scene called \(unknown.sorted().joined(separator: ", ")). There's " + Scenes.all.map(\.name).joined(separator: ", ") + ".")
        exit(2)
    }
    do {
        for scene in Scenes.all where wanted.isEmpty || wanted.contains(scene.name) {
            let began = Date()
            try scene.film(URL(filePath: path).appending(path: scene.name))
            print("\(scene.name): \(String(format: "%.1f", Date().timeIntervalSince(began))) s")
        }
    } catch {
        print("etf-tour stopped: \(error)")
        exit(1)
    }
}
#endif
