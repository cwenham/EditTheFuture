#if os(macOS)
import AppKit
import SwiftUI
import FutureKit
import FutureUI

/// The real panel in a window off the screen, photographed a frame at a time. The engine catches up
/// before each frame, so none shows a line part-way through being worked out.
@MainActor
final class Stage {
    /// Frames a second. GIFs count time in hundredths of a second, so it divides 100.
    static let rate = 20

    let store: ScenarioStore
    let size: CGSize
    private let window: NSWindow
    private let view: NSView
    private let folder: URL
    private var frames = 0

    /// The pointer drawn over the panel, from its top left. The real one isn't there to be drawn.
    var pointer: Pointer?

    struct Pointer {
        enum Hand { case arrow, open, closed }
        var place: CGPoint
        var hand = Hand.arrow
    }

    init(_ definition: ScenarioDefinition, now: Date, size: CGSize, folder: URL) throws {
        store = try ScenarioStore(definition: definition, now: now)
        store.opacity = 1
        self.size = size
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        view = NSHostingView(rootView: PanelView(store: store, actions: PanelActions(hide: {}, copySnapshot: {})))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        window.orderFrontRegardless()
        settle()
    }

    func close() { window.close() }

    /// The focused graph's plot, from the panel's top left.
    var plot: CGRect { PanelView.plotRect(in: size, store: store) }

    /// Runs the app for a moment, and until the engine has nothing left to do.
    func settle(_ seconds: TimeInterval = 0.02) {
        let end = Date().addingTimeInterval(seconds)
        repeat { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.002)) } while Date() < end || !store.isEngineIdle
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        CATransaction.flush()
    }

    /// Shows the time from `start` to `end`.
    func show(from start: Date, to end: Date) {
        store.zoom(by: end.timeIntervalSince(start) / store.frame.span)
        store.pan(by: start.timeIntervalSince(store.frame.start) / store.frame.span)
        settle()
    }

    // MARK: Taking pictures

    /// Takes one frame.
    func shoot() throws {
        settle()
        try autoreleasepool {
            try picture().write(to: folder.appending(path: String(format: "%04d.png", frames)))
        }
        frames += 1
    }

    /// Takes frames for `seconds`, calling `change` before each with how far through it is, 0 to 1,
    /// starting and stopping gently.
    func play(_ seconds: Double, _ change: (Double) -> Void = { _ in }) throws {
        let count = max(1, Int(seconds * Double(Self.rate)))
        for index in 1...count {
            let t = Double(index) / Double(count)
            change(t * t * (3 - 2 * t))
            try shoot()
        }
    }

    /// Moves the pointer in a straight line.
    func movePointer(to place: CGPoint, over seconds: Double) throws {
        let from = pointer?.place ?? place
        try play(seconds) { t in
            self.pointer?.place = CGPoint(x: from.x + (place.x - from.x) * t, y: from.y + (place.y - from.y) * t)
        }
    }

    /// The panel as it is now, at two pixels a point, as a PNG.
    private func picture() throws -> Data {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { throw TourError("No room for a picture.") }
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let pointer, let context = NSGraphicsContext(bitmapImageRep: bitmap) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            // A little larger than life, to be seen once the GIF is made smaller.
            let cursor = pointer.hand.cursor, scale = 1.4
            let width = cursor.image.size.width * scale, height = cursor.image.size.height * scale
            cursor.image.draw(in: NSRect(x: pointer.place.x - cursor.hotSpot.x * scale,
                                         y: size.height - pointer.place.y + cursor.hotSpot.y * scale - height,
                                         width: width, height: height))
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw TourError("The picture couldn't be written.") }
        return png
    }
}

extension Stage.Pointer.Hand {
    @MainActor var cursor: NSCursor {
        switch self {
        case .arrow: .arrow
        case .open: .openHand
        case .closed: .closedHand
        }
    }
}

struct TourError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
#endif
