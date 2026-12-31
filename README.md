# Edit The Future

An infinite, editable graph of values over time. Scroll into the past or the future, add and change events, and watch up to eight linked models update together. It's a Mac app in a floating panel, with an iPhone app begun.

![The panel: savings to 2041 on the big graph, with an index fund, a mortgage, the climate and an energy bill in lanes below](docs/images/panel.png)

The line on the big graph is the **focused** slot. The others run in lanes under it on the same time axis, and one cursor reads them all. Each slot is a model of its own: a formula, a script, a simulation or a feed of real numbers. Slots can read each other, as the energy bill here reads the climate's temperature.

## A tour

### Watch a pandemic cross the world

The World epidemic simulation runs an outbreak in every country and joins them by travel. The map behind the graph shows who's infectious at the cursor, so moving across the waves plays the pandemic country by country. Lockdowns and vaccinations are events on the timeline: change one, and everything after it is worked out again.

![The cursor moves across three waves of a pandemic while the countries on the map behind the graph light up and fade](docs/images/pandemic.gif)

Formulas can read a simulation too. Here one lane counts the countries reached, and the other works out the hospital beds needed.

### Follow an Internet worm through its first hours

The same graph zooms from 80 years down to an hour. This worm spreads by scanning random addresses, as Code Red did in 2001. The ring behind the graph shows how many of the vulnerable computers are still open to it, infected, cleaned up or patched at the cursor.

![The cursor moves over the peak of a worm's infections while the ring behind the graph shifts from vulnerable to infected to cleaned up](docs/images/worm.gif)

### Drag the future

Don't like where the line is going? Take hold of it at any date after now and drag it to where you want it. The label says what you're asking for, the bracket says how far it is from the projection, and the dashed line shows a way there.

![A hand takes hold of the savings line in 2036 and drags it up, down and up again, while the side pane works out what each target needs](docs/images/drag-the-future.gif)

Then choose how to make it happen, starting now. **Ways to get there** lists what would reach the target, smallest change first: put away more each month, start later but save harder, make one deposit, or find a better interest rate. Each one previews on the graph, and **Add event** puts it on the timeline, where ⌘Z takes it back.

![The side pane steps through four ways to reach $150,000 by 2036, then adds the first, and the line moves up to meet the target](docs/images/ways-to-get-there.gif)

### Add events, and see what they do first

Click a date to add a deposit, a withdrawal or a change of any parameter, once or repeating. The dashed line shows the effect before you add it. Or press ⌘K and type `+500 monthly from 2030-01`, `set rate 4% from 2027-06`, or `goto mortgage $0` to jump to the day it's paid off.

![A repeating deposit of $500 a month from 2030, previewed as a dashed line above the projection](docs/images/event.png)

### Compare slots on one graph

⌘-click other slots to draw them over the focused one. Slots in the same unit share the axis, and others get a scale of their own.

![Savings, an index fund and a mortgage on the same axis: the fund passes what's owed in 2035, and the savings in 2039](docs/images/overlay.png)

### Write your own models

A model can be a few lines:

```
step 1 month
param rate = 4.5% range 0%..15% by 0.1% label "Interest rate"
param monthly = 400 range 0..5000 by 50 label "Monthly deposit" as currency
init balance = 18000 label "Balance" as currency
balance[t] = balance[t-1] * (1 + rate / 12) + monthly
on deposit: balance += event.amount
```

The editor colours and completes as you type, checks as you go, and previews the change on the graph before you apply it. For more, write models in Lua or Python, or load WebAssembly plug-ins.

![The formula editor beside the energy bill's graph, with functions and other slots' values to click in](docs/images/formula.png)

### Check it against real readings

Import a CSV, paste from a spreadsheet, query a SQLite database, or pick from 53 ready-made feeds of markets, interest rates, inflation, debt, climate and disease. When your readings leave the range the model projected, a **Drift** alert says so, and **Refit** works out what changed. **Predict with** tries other models and scores each on readings it hasn't seen.

![Savings statements running 12% above the projection, with Refit finding that the monthly deposit is now about $800](docs/images/drift.png)

### Take it with you

<img src="docs/images/iphone.png" width="300" align="right" alt="The iPhone app: the savings graph with a large readout, event chips and the other slots below">

The iPhone app is a full editor for the same kind of scenario: scrub, pinch, add events and edit formulas. Paired with a Mac, it can read events typed in plain language for the Mac's command bar. It's early work, so far run only in the simulator. An iPad version is planned.

### Use it from anywhere

- **⌃⌥Space** shows and hides the panel over whatever you're doing. Hold it to peek.
- **Shortcuts, Siri and Spotlight** can read values, show the timeline and add deposits or withdrawals.
- **`etf`**, the command-line tool inside the app: `etf value savings --at 2030`, `etf data savings --every monthly`.
- **Links** such as `etf://show?timeline=savings&at=2060-01`.
- **Copy** puts a picture, a PDF, a table and the data on the clipboard together.

Scenarios are saved as plain Markdown. Edit `scenario.md` in any editor, and the panel follows within a couple of seconds.

<br clear="right">

## Build and run it

You need a Mac with macOS 14 or later and Xcode 26.

```bash
scripts/build-app.sh
```

```bash
open .build/EditTheFuture.app
```

It lives in the menu bar, with no Dock icon. Press ⌃⌥Space to show the panel.

For Python models, run `scripts/fetch-python.sh` once before building. Without it, slots that use Python are paused.

The iPhone app is in `Apps/iOS/EditTheFuture-iOS.xcodeproj`.

## Work on it

```bash
swift test
```

The engine, the formula language, the views and the rest are separate targets in one Swift package, so other apps can use the engine or embed the graph.

- [docs/DESIGN.md](docs/DESIGN.md): the engine and architecture, with a code map and the roadmap
- [docs/UI.md](docs/UI.md): how the interface works
- [docs/HANDOFF.md](docs/HANDOFF.md): where the work stands and what's next
- [docs/KNOWN-ISSUES.md](docs/KNOWN-ISSUES.md): problems in the app now

The pictures above are the app's own panel, drawn by `scripts/make-tour.sh` with made-up scenarios. Run it again when the panel's look changes.

## License

[MIT](LICENSE)
