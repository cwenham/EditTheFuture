# Edit The Future

A Swift app (Mac first, then iPad and iPhone) showing an infinite, editable graph of values over time, driven by up to 8 linked models.

**Start with [docs/HANDOFF.md](docs/HANDOFF.md)**: where the work stands, what's next, and how to check your work. The design is in [docs/DESIGN.md](docs/DESIGN.md), the UI spec in [docs/UI.md](docs/UI.md), and problems known to be in the app now in [docs/KNOWN-ISSUES.md](docs/KNOWN-ISSUES.md).

## Commands

- Build: `swift build`
- Test: `swift test` (Swift Testing)
- Benchmarks: `swift run -c release etf-bench [engine|state|frames|flick|far|loop|engine-loop|cursor-loop]`; `etf-bench predict readings.csv [step day] [since 1976-01-01]` scores the Forecast models on saved readings
- The README's pictures: `scripts/make-tour.sh [scene…]` (needs ffmpeg) draws the real panel off the screen into `docs/images`. Run it when the panel's look changes.
- Python for scripts: `scripts/fetch-python.sh` once per checkout (into `Vendor/Python`, not in git). Without it, Python slots pause. Run it again if Python's tests show as skipped: SwiftPM caches whether the folder was there.
- A script or plug-in without the app: `swift run etf-script model.lua --through 2040-01-01` (also `.py`, `.wasm`, and `.wat` text, which `--save growth.wasm` turns into a plug-in)
- A feed without the app: `swift run etf-feed "[feed: fred, series: DGS10]" --since 2026-01-01`; `--check` fetches every ready-made feed that needs no key; `--rates GBP,EUR` fetches exchange rates.
- The command-line tool, once the app is built: `.build/EditTheFuture.app/Contents/MacOS/etf help` (`etf value savings --at 2030`, `etf data savings --every monthly`). The app trusts only the copy inside it.
- A stand-in lender for paired devices, without an iPhone: `swift run etf-remote lend` (then Settings › Paired Devices in the app); `etf-remote forget` clears its pairings.
- The iPhone app: `xcodebuild build -project Apps/iOS/EditTheFuture-iOS.xcodeproj -scheme EditTheFuture -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath <scratch>/dd`, then launch `Edit The Future.app` from there in the simulator (HANDOFF.md, Checking your work).
- App: `scripts/build-app.sh`, then `open .build/EditTheFuture.app`. It's a menu bar app; show the panel with ⌃⌥Space or `open "etf://show?timeline=savings&at=2060-01"`.

## Rules

- **Branches:** start each new feature or fix on its own branch from `main`, named like `feature/links-view` or `fix/wheel-scrolling`.
- **Commits:** commit only when the user asks, on that branch. Merge into `main` only when the user asks. The remote is `origin` (github.com/cwenham/EditTheFuture); push only when the user asks.
- **Docs:** keep DESIGN.md and UI.md in step with the code, written plainly.
- **Layers** (DESIGN.md 2.1): `FutureKit` (the store and engine) and `FutureFiles` import no SwiftUI, AppKit or UIKit; colours there are `RGBA`. `FutureUI` is only views. Something the views or the app need from `FutureKit` is `package`, not `public`, unless an app embedding the package needs it too.
- **Styles** (DESIGN.md 2.1): views draw with `Theme` colours (faint fills are `Theme.ink.opacity(…)`) and `.futureFont(size, weight:)`, never fixed colours such as `Color.white` or `.font(.system(size:))`, so an app's `FutureStyle` reaches them. Where a plain `Color` is needed, read `@Environment(\.futureStyle)` and use `style[Theme.x]`.
- **Threads:** the main thread never computes. `ScenarioEngine` (an actor) owns the scenario, and `ScenarioStore` draws from its cached results. Tests `await store.waitUntilIdle()` before reading results.
- **Redraws:** never assign an `@Observable` property its current value. Views read only what they draw (`timelineState()`, `cursorState()`, `statusText()`).
- **Extreme values:** values can be huge, infinite or NaN.
  - Format with `ValueStyle`, which also says what currency money is in.
  - Build ranges with `niceTicks` or `ScenarioStore.laneDomain`.
  - Never convert a model value to `Int`, or build a `ClosedRange` from unchecked numbers.
- **Far-future dates:** compare `Date`s directly. A microsecond nudge is lost past about 2150.
- **Feeds and exchange rates** (DESIGN.md 15.8, 5.11): sign-ins live in the Keychain, never in `scenario.md`, and go only to their own hosts over HTTPS. Tests never touch the network: answer from fixtures through `FeedTransport`, and keep sign-ins in `MemoryCredentialStore`.
- **Simulation modules** (DESIGN.md 6.5): each lives in `Sources/Simulations/<Name>/` as its own target, depending only on `FutureEngine` and `FutureSimulation`, and so do its tests. Data comes from the app through `ModuleDataSource`, never from files or the network. Add new ones to `SimulationCatalog`; app code builds them through the store's `configuration.modules` (`ModuleCatalog.app` by default, which carries the app's data), never `ModuleCatalog.app` directly. `ModuleIsolationTests` checks their imports; `swift build --explicit-target-dependency-import-check error` checks every target's.
- **Scripts** (DESIGN.md 6.4): keep Lua and Python's APIs the same, and test both languages side by side. Nothing may download or install code (no pip), so the app stays within App Store rules.
- **Plug-ins** (DESIGN.md 6.6): WebAssembly plug-ins run in WasmKit, pinned at 0.2.2 (the last that builds with Swift 6.2). Their interface is versioned (`etf_abi`); change it only by adding a version. They import nothing but `etf.log`.
- **Paired devices** (DESIGN.md 7): `FutureRemote` imports no UI framework. Pairing keys live in the Keychain on that device only (`KeychainPairingStore`), never in a file. Every call is checked against what's lent to that device. Tests use `MemoryChannel` and `MemoryPairingStore`, or loopback only (`RemoteListener(loopbackOnly: true)`).
