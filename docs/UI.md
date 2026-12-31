# Edit The Future: UI design

Draft 1, 2026-10-25. Companion to [DESIGN.md](DESIGN.md).

Mockups are on the design canvas at https://claude.ai/artifact/PoMFiacRKa3XwhCmEK9hXM, which stays private until it's shared. The Mac panel artboard is interactive: move the pointer over the graph to scrub the cursor, click the slot chips or lane names to change focus, and drag the opacity slider.

| Artboard | What it shows |
|---|---|
| Mac panel (interactive) | The floating panel over another app: slot chips, focused graph with bands, readings, events, now line, drift pill, lanes, command bar |
| Drag the future | Target handle, proposed path, ranked fixes |
| Add an event | Earlier popover design, since replaced by the docked add-event pane (section 5.3) |
| Glance | Compact HUD pinned over a spreadsheet, hardware wheel toast (the mockup still labels it click-through, which has since been dropped) |
| Slot inspector | Formula editor with a same-step loop error and quick fix, links view with the loop highlighted |
| Menu bar item | Values now and at a pinned date, quick actions, controller and iPhone status |
| Settings | Controllers and paired devices |
| iPad | Apple Pencil sketch of a target path and the fitted plan |
| iPhone app | Single focused slot with a large readout, lanes list, ask bar |
| iPhone surfaces | Live Activity with drift, widgets, Siri answer |

## 1. Principles

1. **The graph is the app.** Chrome stays thin and gets out of the way of the timeline.
2. **Readable at a glance, over other work.** Large readouts, tabular figures, and a translucent window with a floor on contrast.
3. **One command vocabulary.** Everything on screen is also a `Command` (DESIGN.md, 10.1): reachable from keyboard, menus, the command bar, hardware, Shortcuts and the CLI.
4. **Direct manipulation.** Drag the line to set a goal, double-click the timeline to add an event, drag an event to move it.
5. **Color is never the only cue.** Slots carry a number and a name. Past and future differ in line weight and background tint. Generated events are hollow with italic labels. Proposals are dashed.
6. **Nothing changes without a preview.** Natural-language events, goal-seek fixes and Pencil sketches all show a dashed preview and need confirming.

## 2. Visual language

### 2.1 Color tokens (dark, the default)

| Token | Value | Use |
|---|---|---|
| `panel` | `rgba(20,22,27,α)`, α = 0.86 by default, user range 0.60–1.00 | Panel background over a blur of what's behind, or over what's behind as it is when Blur is off |
| `hairline` | `rgba(255,255,255,0.08)` | Dividers, chip borders |
| `text` | `#ECEEF1` | Primary text, values |
| `text.secondary` | `#A3A9B1` | Labels, axes, metadata. At least 4.5:1 at α ≥ 0.60 over a light window |
| `future` | `rgba(255,255,255,0.03)` | Tint right of the now line |
| `before start` | `rgba(0,0,0,0.18)` | Shade left of the scenario's start, where there are only readings |
| `now` | `rgba(255,255,255,0.45)` | Now line |
| `start` | `rgba(255,255,255,0.30)`, dashed 4–4 | Start line, where the models' lines begin |
| `cursor` | `rgba(255,255,255,0.85)` | Shared cursor line; date flag uses `text` on dark |
| `proposal` | `#A9D0FF` | Drag the future, previews, selected fix |
| `warning` | `#FFC77A` on `rgba(255,180,84,0.16)` | Drift alerts |
| `error` | `#FF9C9C` text, `#FF6B6B` strokes | Loops, failed models |
| `success` | `#9FE3C4` | Parsed natural language, positive deltas |
| `reading` | `#ECEEF1` at 85% | Readings: dots on a thin line |

These are `FutureStyle.standard`'s colours (DESIGN.md 2.1). A light style, `FutureStyle.light`, is offered in Settings as the Light theme, or with Match the Mac, and a stronger-contrast version of either (section 7). With Reduce Transparency on, the panel is opaque (α = 1) and the blur is off.

### 2.2 Slot palette

The default color comes from the slot's position and matches the hardware LED for that button. Users can change it.

| Slot | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| Color | `#5AA9FF` | `#4FD1A5` | `#FF9F43` | `#FF7A93` | `#C3A6FF` | `#F2D45C` | `#46C8E0` | `#E8A0D0` |

### 2.3 Type

- **UI:** SF Pro (the system font). Every number uses tabular figures.
- **Formulas:** SF Mono.
- **Sizes (Mac):** 11 axis and small labels, 12 secondary, 13 body, 15 section titles, 18 focused slot name, 22 cursor readout.
- **iOS:** the same sizes +2, following Dynamic Type.
- Sizes are written for the standard style; a style's `fonts.scale` multiplies them, and its `family` replaces SF Pro (not SF Mono) (DESIGN.md 2.1). In the app, Settings sets both: one text size, with 13 points as standard, that everything else is sized against (section 7).

### 2.4 Marks on the graph

| Mark | Drawn as |
|---|---|
| Readings (past) | Dots on a thin line in `reading`, 85% opacity. The dots show while they're at least 6 points apart; closer, just the line. Built for the focused graph, for readings of the value it shows, including readings from before the scenario's start. |
| Before the start | When the view reaches back before the scenario's start, that part of every plot is shaded with `before start`, and a dashed `start` line marks where the models' lines begin. The focused graph labels it "Start · Jan 2020" in `text.secondary`, just left of the line, when there's room there and it doesn't cover the Now label. Only readings are drawn before the start. |
| Projection (future) | Thicker solid line |
| Bands | 25–75% at 16% fill, 10–90% at 12% fill |
| Preview or proposal | Dashed line in `proposal` |
| Held-back test (5.11) | A thin dotted line in `proposal`: the selected model's projection from the last cut-off over the readings it didn't see, with a faint dotted line down the graph at the cut-off |
| Recurring event | Thin bar in the slot color, label at its start |
| One-off event | Filled diamond, label centered above |
| Generated event | Hollow circle, italic secondary label |
| Proposed event | Dashed diamond or dashed bar in `proposal` |
| Event being edited | Ringed in `proposal`; faint once the draft moves it to another date |
| Event lines | A dim 1-point line down the focused graph, in the slot color at 22%, at each event a person added (one-off events and where recurring ones start), so the eye can match a diamond to where the line changes. Drawn behind the lines. Not for generated events or readings. Lines closer than 4 points to the last one are skipped. |
| Drift | Warning pill attached to the now line. The projection from before the latest readings, dotted in `warning`, inside its 10–90% range filled in `warning` at 12% |
| Backdrop | Under everything else, faint: the focused slot's backdrop at the cursor (DESIGN.md, 9.6). The sky map is an oval of the brightest stars, each a dot sized by brightness and tinted by colour, with the celestial equator and the dashed ecliptic, and a point as on the world map. The world map is as large as fits, centred: countries in white at 4.5% with 10% outlines, shaded ones in the slot color from 5% to 40% (countries shaded less than 0.5% aren't filled), and a point as a dot in the slot color with a faint halo. Parts of a whole is a ring left of centre with each part's name and share in a left-aligned column beside it, the parts in the slot color at different strengths. |

**Changes of scale ease.** Each graph fits its values: the focused graph, a slot on its own scale over it (5.12) and every lane. When scrolling, zooming, focusing another slot or overlaying one changes the range, the graph, its axis labels, grid and cursor dots move to the new range over one second rather than jumping. The motion starts fast and slows down, so while scrolling, when the range changes at every step, it follows smoothly. A new range starts from where the graph is drawn now. Focusing a slot with another kind of value (degrees after dollars) changes the scale at once, since there's nothing to ease between. Snapshots show the ranges as they'll end.

### 2.5 The time axis and zoom

Added in November 2026, so a worm that spreads in minutes can be watched (DESIGN.md, 6.5).

- **Zoom** reaches from 80 years down to an hour.
- **Marks on the axis** come in whatever unit suits the view, about ten at most: years (every 1, 2, 5 or 10) over more than two years; months (every 1, 2, 3 or 6, with the year at January and on the first mark: "Nov 2026", "Dec", "Jan 2027") down to two months; days ("15 Mar", every day, every other day, or each Monday) down to four days; then hours and minutes ("09:00", every 5 minutes to 12 hours), with the day at midnight ("15 Mar").
- **The cursor's date**, on its flag and over the readout, is as precise as the view: "Mar 2026" over more than about 13 months, "14 Mar 2026" down to four days, and "14 Mar 2026, 09:05" closer than that. Event labels and most messages still say the month.
- **Easing:** when the view moves on its own, as it does to show a newly added model's curve (5.7), it eases there over a second, fast at first and then slowing, rather than jumping. It zooms around the moment that's in the same place in both views, as a pinch does, so the span changes by the same factor at every moment, however far it goes (26 years to an hour, say). Scrolling or zooming stops it where it is.
- **Settled slots** (DESIGN.md, 4.11) draw a flat line to the edge, though their next point may be decades away: the graph keeps the sample just past each edge when the samples it keeps don't reach it. When every slot has settled, the footer says "Every slot has settled" instead of how far they've been computed.

## 3. Mac panel anatomy

**Window:**
- An `NSPanel` (non-activating, floating level, `.canJoinAllSpaces`, `.fullScreenAuxiliary`), hosting SwiftUI.
- Material background with the opacity from section 2.1. Corner radius 14. The header's Blur checkbox (on by default) turns the blur off, leaving the panel clear so numbers in the windows beneath can be read through it. Like the opacity, it isn't saved between launches.
- Default size 1400×820, minimum 1100×600. Resizable; the frame is remembered per display. The focused graph takes all the height left after the axis, events strip and lanes, so making the window taller makes the graph taller.
- Moves only by dragging the top bar. Drags on the timeline are kept for timeline gestures (drag the future, moving events).
- No click-through mode: the panel always takes clicks while it's visible, and hides with Esc or the hot-key.

**Header:**
- **Scenario menu:** the scenario's name, with a down arrow. Long names are cut short so the chips keep their room. Clicking it opens a menu:
  - Every scenario in the Scenarios folder, in Finder's order, read again each time the menu opens, so folders copied in Finder show up. The open scenario is ticked, and listed even when it's somewhere else. Choosing one saves and closes this one and opens that one in the panel, as Open Scenario… in the menu bar item does.
  - **New Scenario…** makes a scenario with one blank formula, from a name, a start date (the start of this year to begin with) and a currency (the open scenario's to begin with).
  - **Duplicate "Home & money"…** saves this scenario, then copies its folder, readings included but not its cache, under a new name ("Home & money copy"), start and currency.
  - **Edit "Home & money"…** changes the scenario's name, start date, currency, number style, exchange rates and seed: what the heading of `scenario.md` holds (DESIGN.md, 15.2). New Seed picks one at random; an empty seed is the engine's own. Save is one change, which ⌘Z takes back, start date and currency included. A new start or seed works everything out again.
  - **Currency:** what the scenario's money is written in, from a menu of about 40 currencies by name ("British pound (£)"). Slots with a currency of their own keep it (5.7). Changing it changes the symbol, not the slots' own amounts: the form says "Slots' own amounts keep their numbers: £18,000 becomes 18.000 €. Money read from slots in other currencies is converted." (DESIGN.md 5.11). A scenario whose file doesn't name a currency is in US dollars, as before currencies existed. The built-in "Home & money" starts in the Mac's own currency, from its region.
  - **Numbers:** "Each currency's own: 1.234,56 €" (the default), or one style for every slot, shown as an amount in the scenario's currency: 1,234.56, 1.234,56, 1 234,56, 1’234.56 or 12,34,567.89 (DESIGN.md 5.11).
  - **Exchange rates:** "European Central Bank, daily (free)" (the default), "Live, from Open Exchange Rates", or "Don't convert". Live rates show a box for the App ID, which says "Saved in your Keychain" once there is one, a Test button that fetches the latest rate with it without saving anything ("Works: $1 = £0.7531, as of 28 Oct 2026."), what the free plan allows, and a link to get one. Save puts a typed App ID in the Keychain; the scenario only says `rates: openexchangerates`.
  - **Show in Finder** and **Open Other…** (the same chooser as Open Scenario…).

  New, Duplicate and Edit open a small form in a popover that hangs from the name, with Cancel (Esc) and Create, Duplicate or Save (↩). It says what's wrong instead of saving: no name, square brackets in it (the heading's settings use them), a name another scenario's folder already has, or a seed that isn't a whole number. New and Duplicate open what they made. Renaming renames the scenario's folder too (DESIGN.md, 15.1).
- Eight slot chips: number, color and name. Empty slots are dashed with a "+"; clicking one opens the model picker (5.7). Right-clicking a chip opens its menu, and dragging a chip onto another number moves it. A paused slot's chip shows a pause symbol. ⌘- or ⇧-clicking a chip draws that slot over the focused graph too (5.12); its chip is then outlined in its color.
- Now (puts the cursor on now, scrolling back to it if needed), Copy snapshot, an opacity slider with a Blur checkbox beside it, and Hide. The opacity and blur are remembered between launches without asking.

**Focus area:**
- Slot name, the names of any slots drawn over the graph (5.12), and the model summary ("Market model · monthly · median with bands").
- Toggles for Bands, Readings and Events.
- The graph with its y axis.
- A readout column: cursor date, value, what kind of value it is (Reading, Statement, Projection, Median projection, Before the start), and the 10–90% range when there is one. "Reading" shows while the cursor is within the slot's readings of the value the graph shows. Long values shrink to fit.

**Now line:** labelled "Now · Oct 2026". When the latest readings leave the range the model projected for them, a drift pill sits to its left (5.6).

**Events strip:** one row under the time axis for the focused slot. Its label reads "click a date or an event": clicking a one-off event's diamond edits it (5.4), and clicking anywhere else picks that date.

**Side pane:** always visible, docked on the left or right of the timeline. Drag its title bar to the other side, where a drop zone lights up, or use its arrow button; the side is remembered. Drag the edge that faces the timeline to change its width (the pointer becomes the left-right arrow over it), and double-click that edge to put the width back. The Event and Slot tabs share one width, from 260 points, and the Formula tab has its own, from 360; both are remembered, and the timeline always keeps 420 points. It has three tabs:
- **Event:** adds events to the focused slot (5.3).
- **Slot:** the focused slot's name, model, parameters, starting values and display settings (5.7).
- **Formula:** the focused slot's formula editor (5.7). The pane is wider while it shows (480 points until it's dragged).

**Lanes:** one per other slot in the bank. Each lane has:
- the slot number, color bar and name
- what it reads from other slots ("← Climate.temp.mean")
- mute and solo buttons
- a sparkline on the same time axis as the focused graph
- the value at the cursor

Clicking a lane's name focuses that slot. ⌘- or ⇧-clicking a lane's name or graph draws its slot over the focused graph instead (5.12), and the lane's name is then picked out, as a selected file is in Finder.

**Cursor:** one vertical line through the graph and every lane, with a date flag on the time axis. Every readout shows values at the cursor.

**Footer:** the command bar (⌘K), which takes commands, events and questions, plus a status line ("Computed through Dec 2040 · 5 of 8 slots · 1 link").

**Events in plain language** (DESIGN.md 7): with a paired device in Settings › Paired Devices, text the command bar doesn't understand, such as "extra $500 every payday from March", goes to that device to read. A card above the footer, over the bottom of the graph so the graph keeps its size, says it's asking, then shows what would be added in the app's own words ("+$500 every month from Mar 2027 to Savings"), who read it and how ("Read by Ann's iPhone: “payday” as monthly"), with Cancel and Add. Nothing changes until Add, or Return again in the command bar; Esc or changing the text lets it go. A reading for a slot that isn't there, or an event the slot doesn't take, says why, as the etf tool would, and can't be added. A reading with no date is for the cursor, as the command bar's own events are. Commands the bar knows never leave the Mac, and with no paired device it says what it understands, as before.

## 4. Input

### 4.1 Inside the panel

| Input | Does |
|---|---|
| Move the pointer over the graph or lanes | Cursor follows (scrub) |
| Click | Pins the cursor; Esc unpins |
| Mouse with two wheels: horizontal wheel / vertical wheel | Scroll time / zoom time (wheel up zooms in) |
| Mouse with one wheel: wheel / Shift + wheel | Scroll time / zoom time |
| Trackpad or Magic Mouse: swipe / pinch, Shift or ⌘ + swipe | Scroll time / zoom time |
| ⌥-scroll | Zoom the value axis (auto-fit is the default; ⌥0 resets) |
| ← / → | Move the cursor one step; ⇧ moves one year |
| T, or the Now button | Jump to now |
| 1–8 | Focus the slot at that position |
| S / M | Solo or mute the focused slot |
| [ / ] | Previous or next bank |
| Click the graph or events strip | Pick that date for the add-event pane and put the keyboard in its amount field |
| Click a lane's graph | The same, and switch the pane (and focus) to that lane's slot |
| ⌘-click a lane or a slot chip | Draw that slot over the focused graph, or take it off (5.12) |
| ⇧-click a lane or a slot chip | Draw every slot from the focused one to that one over the graph (5.12) |
| Click an event's diamond | Load the event into the add-event pane to change or delete it (5.4) |
| E | Pick the cursor's date for the add-event pane |
| Drag the projection | Drag the future (5.2) |
| ⇧-drag the projection | Sketch a target curve |
| ⌘C / ⇧⌘C | Copy snapshot / copy data |
| ⌘K | Command bar |
| ⌘I | The side pane's Slot tab for the focused slot (pressed again, back to Event) |
| ⌥⌘I | The side pane's Formula tab for the focused slot |
| ⌘↩ | In the Formula tab: apply the formula |
| ⌘L | Links view (planned) |
| Right-click or ⌃-click a slot chip | The chip's menu (5.7). ⌃-click is always a right-click: on a lane it does nothing |
| Esc | Cancel the current gesture, then leave the field being edited, then hide the panel |

**Changing the keys:** Settings' Shortcuts (section 7) can change or turn off the keys above that do one thing: ← → and ⇧← ⇧→, T, E, + and −, ⌘K, ⌘I, ⌥⌘I and ⇧⌘C, and also ⌘+ ⌘− ⌘0 (text size). The graph's keys can be plain keys, since they only work when no text field is being typed in; the panel's work while typing only if they hold ⌘ or ⌃, and never take ⌘A, ⌘C, ⌘V, ⌘X, ⌘Z or the arrows from a text field. Keys are matched by what they type, so ⌘+ works on any keyboard, and ⌘= and = also make the text larger and zoom in while those actions keep their standard keys. The tooltips and the command bar's badge name the keys as they are. The Mac's own keys stay as they are and can't be given to anything else: ⌘C (copy a snapshot), ⌘Z and ⇧⌘Z (undo and redo), ⌘, (Settings), and ⌘V, ⌘X, ⌘A and ⌘Q. So do Esc, ⌘↩, 1–8, and ↑ ↓ among Drag the future's fixes.

**Where the wheel works:** the wheel and trackpad swipes move time only while the pointer is over the graphs and lanes. Anywhere else they scroll what's under the pointer, such as the formula editor, the insert palette or the Slot tab. Pinching zooms time anywhere in the panel.

**Mouse wheels:** macOS doesn't report how many wheels a mouse has, so the app watches for one. The first wheel event with a horizontal movement and no Shift held can only come from a horizontal wheel. From then on the vertical wheel zooms, and the app says so in the status line. (macOS turns Shift + vertical wheel into horizontal movement, so those events don't count.) The finding is remembered. Settings can say which wheels the mouse has instead, or forget a wheel it found (section 7). Zooming centres on the pointer.

### 4.2 Global hot-keys

All of these can be changed or turned off in Settings (section 7). Defaults include Control because sandboxed apps on macOS 15 can't register Option-only shortcuts.

| Hot-key | Does |
|---|---|
| ⌃⌥Space, tap | Toggle the panel |
| ⌃⌥Space, hold for more than 250 ms | Peek: shown while held, hidden on release |
| ⌃⌥C | Copy snapshot without showing the panel |
| ⌃⌥E | Show the panel with the add-event pane's date at now and the keyboard in its amount field |

**Peek:**
- The panel appears within one frame (no slide animation), without taking keyboard focus from the app you're in.
- Releasing the key hides it.
- While peeking, the hardware wheel scrubs the cursor.
- The hardware peek button behaves the same way.

### 4.3 Hardware

Commands come through the MIDI profile (DESIGN.md, 12.3):
- Slot buttons focus slots. Toggle and Peek match the hot-keys.
- The wheel follows its mode. When the mode changes, a toast shows the new mode (the Glance artboard).
- Slot LEDs mirror slot colors, and pulse while a slot computes.

### 4.4 From outside: the etf tool, Shortcuts and Siri

The open scenario answers questions and takes commands from outside the panel (DESIGN.md, 10.3 and 10.4). What they change shows in the panel at once, saves, and can be undone like any edit.

- **Questions** don't move anything: `etf value savings --at 2030` prints `£96,420`; Siri says "Savings will be £96,420 in Jan 2030." and shows the slot's line from now to then, with a dot at the date.
- **Moving the panel:** `etf show`, `etf goto` and `etf focus`, and Shortcuts' Show Timeline, bring the panel up. `now`, `scroll` and `zoom` move it without showing it.
- **Changes** say what they did, in the command bar's words: "Added +£500 every month from Jan 2027 to Savings". `etf reading` and Shortcuts' Add Reading add a reading (5.10): "Added a reading of balance, £41,200, on 1 Oct 2026 in Savings". The footer shows the same message. Shortcuts asks before each change ("Add +£500 every month from Jan 2027 to Savings?"); the etf tool doesn't, as the keyboard doesn't.
- **Removing a slot** from outside opens the Slot tab with its question, as the command bar does. Nothing is removed until it's confirmed there.
- **Started by the etf tool**, the app opens its scenario with the panel hidden, so a script reading values doesn't put a window on the screen.
- **Mistakes** say what's wrong and what would work: "Savings is in British pounds. Give the amount in £, or without a currency." "Savings has no value called “colour”. Its values: balance, rate, monthly."

## 5. Interactions

### 5.1 Scrubbing and the cursor

- Scrubbing is free; computation follows lazily. If the cursor moves past what's computed, the readout shows a small spinner and the lanes fill in as results arrive.
- **Commands and a still pointer:** when a command places the cursor (an `etf://show?at=` link, `goto`, `etf show --at`, Show Timeline in Shortcuts, Now or T, ← and →), it stays there until the pointer itself moves, even with the pointer resting over the graph. Once the pointer moves more than a point, the cursor follows it again. Scrolling and zooming with the wheel still carry the cursor along while it waits.
  - Before, the cursor slid back to a resting pointer within a second: SwiftUI reports hover under a pointer that hasn't moved, for example when a link shows the panel under it.
- **Before the start:** the models' lines begin at the scenario's start, but readings often go back further (a feed of Europe's temperatures starts in 1850).
  - **How far back:** the view and the cursor reach back to the earliest reading of the value any slot's graph shows. Without readings before the start, they stop at the start, as before. Taking readings away brings the view back within reach.
  - **Opening:** the panel still opens at the start at the earliest, so readings before it are a scroll away. Opening a few months before the start showed only a sliver of shade at the left edge, too narrow for its label.
  - **The readout:** before the start, the focused slot's latest reading at the cursor, with "Reading", while the cursor is within its readings. Otherwise "—" and "Before the start". The lanes show "—".
  - **Clicking** before the start picks the start for a new event, the earliest date the Event tab takes.
  - Models don't run backwards from the start yet (hindcast, DESIGN.md 4.6).
- **Go to a date or a value:** the command bar's `goto` moves the cursor.
  - **Dates:** `goto 2035`, `goto Jun 2035`.
  - **Values:** `goto 100°C`, `goto mortgage $0`. The cursor lands where the line first reaches the value, looking ahead from now, rising or falling depending on where it starts. The slot is focused, and the footer says when ("Climate reaches 100.0 °C in Jul 4699").
  - **Which slot:** the unit picks it: the focused slot if it's in that unit, otherwise the only slot that is. If several are, it asks for a name (`goto savings $1M`). A bare number needs a slot name, since `goto 2035` means the year.
  - **Units:** money (`$1.5m`, `£250k`, `500€`, `2bn dollars`, `2k EUR`, `500 pounds`), °C (`25°C`, `25 c`, `25 degrees`) and °F, converted to °C.
  - **Numbers** are read in the focused slot's style: `+1.234,50` is 1234.5 in a slot in euros (DESIGN.md 5.11).
  - **Currencies:** a symbol goes before or after the number, and a code or word after it. A currency typed has to be the slot's, since nothing converts between them: `goto savings $5` in a scenario in pounds says "Savings is in British pounds, not US dollars." A shared symbol counts for every currency written with it, so `$` finds a slot in Canadian dollars (CA$) too. Without a currency, `goto £1M` and `goto 1M` differ only in that the first picks a slot in money.
  - **Limits:** the search runs on the engine's thread and gives up after 10,000 years.
- On iPhone, scrubbing gives a light haptic tick at each year.

### 5.2 Drag the future

Built in November 2026, apart from sketching (step 5). DESIGN.md, 8.1.

1. **Grab:** with the cursor after now, a grab handle sits on the focused line at the cursor: a ring in `proposal` that shows when the pointer is over it, with the open hand. It follows the cursor, so it's under the pointer whenever the pointer is near the line. A target can be set after now on a slot that runs, when a change can start before it.
2. **Drag:** dragging up or down sets a target at that date. While dragging, the graph's range holds still, and the target snaps to a round step of it (a two-hundredth of the range, rounded down to a power of ten: $1,000 on a $300k graph), so it reads "$200,000 by Jan 2038". On letting go, the range takes in the target and the path.
3. **On the graph:** the target as a filled `proposal` circle with a halo, its label in a light pill ("$200,000 by Jan 2038") above it, or below it when the target is below the line, so it stays off the gap, a dashed guide down the graph at its date, the line's value there as it is (a hollow dot), and a bracket between them with the gap beside it ("+$60,051"). Near the graph's top or bottom the label goes on the other side of the target, and the gap's amount is left out if the label would cover it. The line as it is fades to 45%, and the selected fix's line is drawn dashed in `proposal` from where its change starts. The events strip shows the change's date as a dashed diamond.
4. **Solve:** each new target asks the solver again. One still waiting is replaced by the newest, so solving keeps up at its own pace without falling behind the drag. It runs on the engine's thread, so the panel keeps drawing.
5. **Choose a fix:** while a target is set, the side pane shows "Ways to get there" in place of its tab:
   - "Reaching $200,000 by Jan 2038 needs $60,051 more than the current projection of $139,949."
   - **Change:** Anything, one of the slot's parameters by its label, or a one-off event of a kind it takes ("One-off deposit").
   - **Starting:** the slot's next point after now, the next January, and the January three years on, while they're before the target.
   - **The fixes**, smallest change first, at most five, the first tagged "Smallest change": each parameter set from the start ("Monthly deposit $743 from Nov 2026", "+$343 from $400"; "Interest rate 8.489% from Nov 2026", "+3.99 points from 4.5%"), the same from the last start ("Starts later, so it changes more."), and one-off events ("One deposit of $36,366 in Nov 2026", "Once, then everything as before"). A change that can't reach the target within its range, or moves the line the wrong way (a withdrawal can't raise it), isn't listed. Values are whole units from 100 up and four significant figures below, so the line lands within a few units of the target. The size of a change is its share of the parameter's range (or of its value, without a range), or an amount's share of the line's size.
   - In a short panel the fixes scroll, and the menus above them and the buttons below stay in view.
   - Clicking a fix, or ↑ and ↓, selects it and shows its line. **Add event** (⌘↩) adds its event, which undo takes back, and the footer says "Added: Monthly deposit $743 from Nov 2026. Savings reaches $200,000 in Jan 2038." **Cancel** (Esc) drops the target. Esc cancels the target before it hides the panel.
   - Dragging the target again moves it. Focusing another slot drops it.
6. **Sketch instead** (not built yet): ⇧-drag draws a whole curve, and the solver fits several events to it. Apple Pencil does the same on iPad (section 8).

### 5.3 Adding an event

- **The pane:** the side pane's Event tab, always visible and docked beside the timeline, so you can scroll as far as you like into the future and watch a draft's effect play out. It never scrolls with the graph.
  - Docks on the left or right. Drag its title bar to the other side (drop zones light up), or press its arrow button. The side is remembered.
  - Follows the focused slot. Switching slots keeps the amount and date when the new slot handles the same kind of event.
- **When:** defaults to now. Clicking the graph or events strip picks that date, at the start of its day, or at its minute when the view is zoomed in to a few days or less (2.5); clicking a lane picks the date and switches to that lane's slot. "Now" puts it back. The date picker also shows and edits the time.
- **The form:**
  - A kind control offering only what the slot's model handles (Deposit, Withdraw, Overpay…), plus Set parameter when the model has parameters.
  - Amount (or parameter and new value), and repeats.
- **Preview:** as soon as the draft is complete, a dashed line shows the new future on the graph. The pane shows the effect at the cursor and at the right edge of the view; both update as you move the pointer and scroll. The preview is computed by trying the event and taking it out again, and is computed one screen ahead so scrolling stays smooth.
- **Confirm:** ↩ in the amount field or Add event adds it (undoable), then clears the amount and puts the date back to now. Clear empties the form. Mistakes get a message under the form ("Enter an amount, e.g. 500 or 1.2k").
- **Currency:** amounts are in the slot's currency and style, and labels show it ("+£500 every month", "+500 € every month"). Amounts are typed in the slot's style too: "1.234,50" in a slot in euros. An event being edited shows its amount the same way ("6.000"). An amount can be typed with it (`£500`) or without. One typed in another currency isn't added: "This slot is in British pounds. Type the amount in £, or without a currency." The command bar's `+€500` says the same.
- **Other ways in:** E picks the cursor's date; ⌃⌥E from any app shows the panel with the date at now; the command bar takes quick adds (`+500 monthly from 2027-03`).
- **Describe it:** a natural-language field will come first once a provider is available (DESIGN.md, section 7), showing what was understood and which device answered ("via iPhone 17"). Not in M1.

### 5.4 Editing and moving events

- **Open:** clicking a one-off event's diamond, or a repeating event's bar or label, loads it into the Event tab: its kind, its amount (or parameter and value), its date and how often it repeats. A click within 8 points of a diamond counts, and the pointer turns into a hand over a diamond, a bar or a repeating event's label. The pane says "Editing an event"; the diamond gets a ring, or the bar turns `proposal` and thicker. Generated events' circles can't be edited (5.5), so a click on one picks a date.
- **Repeating events** keep their end ("until") and count when saved, though the pane doesn't show them. One that repeats in a way the Repeats menu can't show (every 3 days), or a repeating parameter change, is left for scenario.md, and clicking it says so.
- **Change:** anything in the form.
  - Picking a date moves the event: click the graph, press E, or use the date picker. The old diamond fades, and a dashed one shows the new date.
  - Choosing a repeat turns a one-off event into a repeating one, and Never turns a repeating one into a one-off.
  - The dashed line previews the scenario with the event as edited, in place of the old one. The effect counts from whichever date is earlier, so moving an event later shows the difference from where it was.
- **Save** (or ↩) replaces the event, as one change that undo takes back. **Cancel** (or Esc) leaves it as it was. Either way, the pane goes back to what it held before the click.
- **Delete…** asks first, in the pane (DESIGN.md, section 13), then removes the event. Undo brings it back.
- **Stopping:** focusing another slot or pressing ⌃⌥E stops editing, and so does undoing the event's addition.
- **Limits:** the pane changes one value at a time. An event that sets several parameters, or carries values other than an amount, can't be loaded; clicking one says to change it in scenario.md.
- **VoiceOver:** the events strip has an "Edit" action for each one-off and repeating event in view.
- **The strip's layout:** repeating events that overlap in time get rows of their own, up to three. Labels never cover each other: the edited event's goes first, then one-off events', repeating events' and generated ones', each from the left, and a label that would touch one already placed is left out. Hovering over the event still shows it. Drawing and clicks use the same layout (`EventsStrip.layout`).
- **Labels:** deposits, withdrawals and overpayments are money ("+$500", "−$100 overpayment every month"). Other kinds say their name, with the amount in money only when the slot's graph shows money ("Vaccinate 6,000 every week").
- **Not built yet:** dragging a marker sideways to move it in time, snapping to step boundaries (hold ⌥ to move freely).
- Undo and redo cover every change.

### 5.5 Generated events

- Hovering shows where an event came from ("From Climate: temp above 30 °C, 14 Jul 2027").
- Actions: **Pin** turns it into a fixed authored event; **Suppress** asks what happens without it.

### 5.6 Drift alerts

Built in November 2026 (DESIGN.md, 8.2).

- **When:** a slot drifts when the latest of its readings, of the value its graph shows, fall outside the range its model projected for them. The check hides the last year of readings from the model, projects the model from the point before them with the slot's own values, and sizes the range from how far earlier projections a year long missed (the middle 80% of misses, 10–90%, widening with the distance ahead). The last reading must be outside the range, and so must most of the last three, on the same side, so one odd reading isn't drift.
- **Short and sparse series:** readings spanning less than five years check their last fifth instead of a year, and the stretch always holds at least the last three readings, so yearly readings check their last three years. Too few readings, or too little history before them (three earlier stretches), and there's no check.
- **When it runs:** shortly after a slot's readings, model, values or events change (a feed bringing new readings, Refit's Apply), and when the scenario opens. It runs off the main thread and the engine's, one slot at a time, so the panel keeps scrolling. Each slot is checked again only when something it depends on changed.
- **The pill:** "⚠ Drift · 20.0% above the projection", in `warning` on its fill, just left of the now line at the Now label's height, or right of the label when there's no room on the left. Its help says more: "Debt's readings since Sep 2025 are running 20.0% above what its model projected for them. Click to refit to the last year of readings." Amounts are a percent of the projection for amounts above zero, or the value's own units for temperatures, percents and values that reach zero ("0.8 °C below the projection").
- **On the graph:** while the focused slot drifts, its projection from before the latest readings is drawn dotted in `warning`, inside its range filled in `warning` at 12%, so the readings can be seen leaving it.
- **Lanes:** a drifting slot's lane has a warning triangle after its name, whose help says the same as the pill's.
- **Clicking the pill** focuses the slot and opens Refit (5.11) set to the last year of readings: the model's values fitted again, shown as a preview before anything changes.
- **Notifications:** when a slot starts drifting while the panel is hidden, the Mac sends a notification ("Debt is drifting"), asking for permission the first time. Clicking it shows the panel with Refit open. Each drift is notified once, until newer readings drift again; the app remembers which, so opening the scenario again doesn't repeat one.

### 5.7 Models and slots

**Models and slots are separate things:**
- A **model** is a reusable definition: a formula, a script or a plug-in. The model library lists them.
- A **slot** holds one model, with its own name, color, parameter values, events and readings. Two slots can hold the same model, for example two savings accounts.
- Formulas and scripts are copied into the slot when it's added, so changing one slot never changes another. Plug-ins are referred to by their file name, since there's no source to copy (DESIGN.md, 6.6).
- **Slots keep their positions.** Removing one leaves a gap, so the others keep their numbers, colors and hardware buttons. A scenario always keeps at least one slot.

**The model picker** is a popover. It opens from an empty chip or its menu to add a model, and from a chip's Change model… or the Slot tab's Change… to give a slot a different one.
- A search field at the top. Categories on the left: Money, Growth, Climate, Health, Physics, Blank and Plug-ins. Plug-ins lists the WebAssembly plug-ins in the `wasm` folder of the app's Libraries folder, each under the name and summary it gives itself, or its file's name (DESIGN.md, 6.6). They're found off the main thread each time the picker opens, so a plug-in just added shows up without restarting. With none, it says where to put them. Blank has a small formula, a small Lua script and a small Python script to start your own from; adding one opens the Formula tab.
- Changing a model starts on the slot's current model.
- Each model shows its kind (Formula, Lua, Python, Swift or Plug-in; later Remote) and a one-line description. Python models are listed only when the app includes Python (DESIGN.md, 6.4). Swift models are simulation modules built into the app (DESIGN.md, 6.5), such as Epidemic under Health. A plug-in's slot is like a module's: the Formula tab says it's a WebAssembly plug-in built outside the app, with no formula to edit, and Predict with offers no Edit formula….
- The detail shows a preview of the model's line over 20 years with its defaults, its parameters and starting values, its step, and the events it handles and sends. The preview is computed off the main thread. A model that reads another slot, like Energy bill, has no preview on its own.
- **Add to slot N** adds the model with its defaults, focuses the slot and opens the Slot tab. ↩ does the same, and Esc closes the picker.
- **Beginning at the cursor:** a simulation that something sets off, such as an outbreak or a worm, begins where you're looking rather than at the scenario's start, which may be decades away. Its new slot gets the setting-off event at the cursor (`infect` 10 for the Internet worm, `imported` 10 for the epidemics), at the start of the cursor's day, or at its minute when zoomed in to a few days or less, and starts with nobody infected, so nothing happens before it. The message says so ("Added Internet worm to slot 7 as Worm, starting with its infect event on 3 Nov 2026, 14:07"). Then the view eases (2.5) to where the line does its changing: the event a tenth of the way in, and the line's rise and fall filling most of the width, from an hour for a fast worm to a year or so for an epidemic. The cursor goes to the event. It's an ordinary event of the slot's own: click it on the events strip to change its date, time or amount, or delete it. Undo takes the slot and its event away together.
  - The engine finds where the line does its changing by looking ahead an hour, then four times as far each time, until a longer look adds less than 1% to how far the line moves up and down, or the next look would take more than about a second. The view ends a little after the line has made 99% of its moves.
  - Moving the view before the answer comes keeps it where you put it.
- **Changing** a slot's model keeps the slot's name, color, events and readings. Parameter and starting values carry over wherever the new model has one of the same name. The picker says when some of the slot's events won't apply ("2 deposit events won't apply to this model"). They're kept, but ignored. A simulation with a setting-off event begins at the cursor as above, unless the slot already has an event of that kind.

**The Slot tab** in the side pane (⌘I) shows the focused slot:
- **Name.** Names start with a letter and can use letters, digits and spaces. Formulas write them without spaces: "Rainy day fund" is `RainyDayFund`. Renaming a slot updates the formulas and scripts in other slots that refer to it, so `Climate.temp` becomes `Weather.temp`, and `"Climate.temp"` in a script becomes `"Weather.temp"`.
- **Model:** its name and kind, with Change…. Under it, Edit formula… and, for a slot with readings of one of its values, Refit… (5.11). For such slots, the name is the Predict with menu: "Predict with Hold the latest ⌄" (5.11).
- **Parameters:** each has its label and value, and a slider when the model gives it a range.
  - A long label wraps to a second line beside the field. Hovering over it shows the parameter's name in the formula, its whole label and, when the model says, what it means: "scanRate: Scans a second per infected host" and "How many random addresses each infected computer tries every second…". The same hover text is on the label in Refit, Predict with's fitted values and the model picker.
  - The field is at least 96 points wide and grows with the number in it, so "4,000,000,000" isn't cut short.
  - **Places:** a latitude and longitude, found by name (`originLatitude` and `originLongitude`, `latitude` and `longitude`, or `lat` and `lon`, `lng` or `long`), are plain fields with no slider, written in signed degrees with up to four decimals ("51.5", "−0.1"). Above them, a Country menu lists the countries with people in them by name; choosing one sets both to where the world map puts its name, as one change that undo takes back. Its title is the country nearest the place now: "Nearest: United Kingdom", which is where the World epidemic starts. Either field also reads coordinates as they're pasted: "51.5074° N", "51°30′26″N", or both together, "51.5074, -0.1278" or "51°30′26″N 0°7′39″W", which set both fields at once. Anything else, or a latitude past 90 or longitude past 180, says what to try. Targets (6) don't offer moving a place as a fix.
  - These are the values the slot starts with. Changes from a date are events: they're added in the Event tab and listed under the slider ("Changes to 4.0% from Jun 2027"). "Change from a date…" opens the Event tab, ready to set that parameter.
  - While a slider is dragged, a dashed line shows the slot's new future. Letting go applies it.
  - Typing a value and pressing ↩ applies it straight away. Percent parameters are typed in percent: "6" means 6%.
  - A changed parameter has a reset button that puts back the model's default.
  - Every change can be undone.
- **Starting values:** the model's `init` values, such as a starting balance, at the scenario's start date. They're typed and reset the same way.
- **Readings:** where the slot's readings come from (5.10). Each feed shows its title, its source, what it's fetching and what it's readings of ("FRED · DGS10 → rate, as a percent"), and how many readings it has, to when, and when it was checked ("1,704 readings to Oct 2026 · checked 5 min. ago"). While it's fetching, "Fetching…"; when a fetch failed, why, in red. Edit… opens the feed setup screen; × removes the feed, which undo brings back; the refresh button fetches the slot's feeds now. Readings from files and databases are listed too, to be edited in `scenario.md`. Add a feed… opens the feed setup screen.
- **Display:** which of the model's values the graph shows, its format (currency, temperature, percent or number), its currency, its backdrop and its color. A slot with a color of its own has a reset button that puts back its position's color.
- **Backdrop** (DESIGN.md, 9.6): None, then each backdrop with each of the slot's fields it draws ("Parts of a whole: Where everyone is"), "World map: Position" for a slot with latitude and longitude values, and "Sky map: Position" for one with declination and right ascension. It shows only when there's something to choose, or the slot already has one. Choosing is one change that undo takes back.
  - **Currency** shows when anything in the slot is money: what the graph shows, or a parameter or starting value marked `as currency`. "Scenario's (£)" follows the scenario's currency (3); any other choice is the slot's own, for something priced elsewhere, such as a US stock in a scenario in pounds. It relabels the slot's own money everywhere: the axis, readouts, lane, parameters, sliders, events and Predict with's scores, in the currency's own style ("1.234 €"). A ready-made feed in US dollars (oil, the S&P 500 fund, Treasury prices, the national debt) gets its slot in US dollars.
  - **Converted:** under the menu, a slot that reads money from slots in other currencies says so: "Reads Stocks.value in US dollars, converted to British pounds at the European Central Bank's daily rates. $1 = £0.7526 on 28 Oct 2026." Then "Fetching exchange rates…", or why the last fetch failed, in red, and Exchange rates…, which opens the scenario's Edit form. The lane says it too: "← Stocks.value ($→£)". A slot waiting for rates is paused with "Waiting for exchange rates from US dollars to British pounds, to convert Stocks.value.", and so are the slots that read it.
- **Duplicate** copies the slot, with its events, to the next free position.
- **Remove** asks first, at the top of the pane: "Remove Climate and its 2 events? Energy bill reads Climate.temp, so it will pause. You can undo this." Undo brings the slot back with its events, and focuses it.
- Event markers name parameter changes the way the model does: "Interest rate → 4%".

**The chip menu** (right-click a chip): Slot settings, Change model…, Duplicate, Move to slot (1–8), Remove…. An empty chip's menu has Add a model…. Dragging a chip onto another number moves the slot there, swapping with any slot already there. A moved slot takes its new position's default color unless it has a color of its own.

**Paused slots:** a slot pauses when:
- it reads a slot or value that isn't there,
- it listens for events from a slot that isn't there or doesn't emit them,
- it's part of a same-step loop with other slots, or
- it reads from a paused slot.

A paused slot shows "Paused" and the reason in place of its line and values, and its chip shows a pause symbol. It never shows stale numbers. It runs again as soon as the problem goes away, for example after undoing a removal.

**Stopped slots:** a script that raises an error while running stops at that step.
- Its line ends there.
- The graph shows "Stopped", the line number and the message at its top, and a lane shows them at its right.
- The footer says when it stopped ("Fails stopped after Jan 2030: line 4: too far").
- The Formula tab lists the error at its line.
- Any edit clears it. If the error is still there, the next computation finds it again.

**Command bar:** `add savings account` adds a model to the first free slot, `add loan to 7` to slot 7, and `remove climate` asks to remove a slot in the Slot tab. 1–8 focus by position; an empty position says how to fill it.

**The Formula tab** (⌥⌘I, or Edit formula… in the Slot tab) edits the focused slot's formula, or its script (Edit script…). The side pane widens to 480 points while it shows, or to the width it was last dragged to. A slot whose model is a module has no text to edit: the tab says the model is built into the app in Swift, that its values are in the Slot tab, and that Change model… offers a blank formula or script for writing one's own. The Slot tab and Predict with don't offer Edit formula… for it.
- **The editor:** SF Mono with line numbers. Keywords are purple, numbers amber, `[t]` and `[t-1]` green, other slots' values and `event.amount` blue, built-ins cyan, labels green and comments grey.
- **Completion:** typing a name opens a list under the caret of what fits there.
  - In an expression: this formula's values and parameters, other slots (choosing one goes straight on to its values), functions (the caret lands between the brackets), built-ins and `and`, `or`, `not`.
  - After `Climate.temp.`, the resampling rules. At the start of a line, the statements. After `step 1`, time units. After `as`, kinds of value. After `on Climate.`, its events too.
  - ↑ and ↓ choose, ↩ or Tab puts the choice in, and Esc closes the list. A second Esc leaves the editor. Nothing is offered inside comments or labels.
- **Insert palette**, under the editor: functions, time and constants, this formula's names, and each other slot's values and events, as chips. Clicking one puts it at the caret, and hovering explains it.
- **Checking:** 300 ms after typing stops, the formula is checked. A mistake gets a dotted underline on the word (or the line), a faint band on its line, and a red line number. A box under the editor explains up to three problems, with their lines, and offers fixes as buttons:
  - a misspelt name or function: "Use rate"
  - a value that uses itself, or two values that use each other, within the same step: "Use balance[t-1]"
  - another slot, value or event that isn't there: "Use Climate.temp"
  - a same-step loop with another slot: "Use EnergyBill.bill[t-1]"
  - taking away a value another slot reads: "Energy bill would pause", as a warning.
- **Preview:** while the formula has no mistakes and the slot would run, the graph shows its new line dashed.
- **Apply** (⌘↩) makes the draft the slot's formula; undo puts the old one back. The model's name gets "(edited)". If the value the graph showed is gone, it shows the formula's first value instead. Mistakes block Apply; warnings don't, and the slots they name pause.
- **Revert** puts the slot's formula back. A draft is kept per slot until it's applied or reverted, so switching tabs or slots loses nothing; "Not applied" marks one.
- **Scripts** (Lua and Python, DESIGN.md 6.4) use the same tab, with these differences:
  - **Colouring by language.** The script API (`every`, `param`, `emit`…) is cyan, the language's own functions and modules pink, keywords purple, and other slots' references inside strings and `s.`, `t.` and `e.` fields blue.
  - **Completion:**
    - Inside a string: other slots, then a slot's values and events.
    - After `s.`: the script's parameters, values and inputs.
    - After `t.`: the time fields. After `e.`: an event's kind, slot and date.
    - Elsewhere: the script API, the language's functions and keywords.
  - **Insert palette:** the script API, inserted as a template in the script's language; `t.` fields; this script's `s.` names; other slots' values and events.
  - **Checks:**
    - Loading the script finds syntax errors and mistakes in declarations, at their line.
    - The dashed preview runs the draft and adds any error it raises, such as "s.wrost isn't declared. … Did you mean s.worst?".
    - Problems with other slots point inside the reference string, with the same fixes as formulas.
  - **Applying** a blank model's script keeps its name, such as "Custom Lua script", without "(edited)".

**Planned:**
- **Variables, Events and Readings** beside the formula, as in the mockup, with each value at the cursor.
- **Saving to the library:** a slot's model saved as "Your models".
- **Links view (⌘L):** slots as nodes, connections as wires.
  - Solid wire: same step. Dashed wire: previous step. Wires in a loop turn red.
  - Dragging from an output to another slot creates a connection, with resampling and timing pickers.

### 5.8 Glance HUD

- A compact card pinned to a screen corner. It doesn't take keyboard focus.
- Shows chosen slots at now and at a pinned date, each with a sparkline.
- Clicking it opens the full panel. Holding ⌃⌥Space peeks the full panel.

### 5.9 Copy snapshot

- **What's copied:** the focused slot and the visible lanes over the visible range. A setting can limit it to the focused slot.
- **Formats:** PNG, PDF, tab-separated data and the app's own snapshot format, all at once (DESIGN.md, section 11).
- **Feedback:** a brief flash and a toast: "Copied image, PDF, table and snapshot."

### 5.10 Data feeds

A feed fetches readings from a public source and keeps them up to date (DESIGN.md, 15.8). Readings correct the slot's model: a reading of a parameter sets it from its date, and a reading of a value replaces it (DESIGN.md, 4.6).

**Where it opens:**
- **Add a feed…** in the Slot tab's Readings, for the focused slot.
- **Edit…** on one of the slot's feeds.
- **Add a data feed…** in an empty chip's menu, and **Data feed…** at the bottom of the model picker's categories when adding a model. These give the feed a slot of its own, with the "Hold the latest" model (once called "Data series"), which follows its readings and holds the latest one. Predict with (5.11) offers other ways to project it, compared on its readings.

**The feed setup screen** is a popover, 880 × 560, laid out like the model picker:
- A search field at the top ("debt, CPI, rain, flu…"), searching titles, descriptions, sources and settings.
- **Categories** on the left: Markets, Rates and bonds, Debt, Inflation, Climate, Migration, Disease, and Any source. "Most sources are free and need no key."
- **Ready-made feeds** in the middle, each with its source. A key marks the ones that need one. Any source has any FRED series, World Bank indicator, BLS series, Fiscal Data dataset or open data portal dataset, and CSV or JSON at a web address.
- **The feed**, on the right:
  - Its name, a description, the source with a link to its website, and what its values are ("percent", "°C above the 1901–2000 average").
  - **What to fetch:** the source's settings, filled in from the ready-made feed: a series, a dataset and field, a country, a place. A ⌄ menu beside a setting offers common values (countries, US states' temperature series, BLS series). Help under each says where to find its value.
  - **How to use the readings:** which of the slot's parameters and values the readings are of (the value the graph shows to start); Convert (none, percent points to a fraction, °F to °C), set to fit when the source's units differ from the variable's; how often to check (as the source updates, hourly, daily, weekly, monthly); and the earliest reading.
  - **Sign-in:** whether the source needs one (Not needed, Optional, Needed), what a key changes, and a link to get one ("Get a free key"). A box to paste the key, with an eye button to show it. Sources at a web address also offer a key in a header, a bearer token, or a username and password, in a menu, with the parameter's or header's name. When one is saved: "A sign-in for fred is saved. Paste a new one to replace it", with Forget. Under it: "Kept in your Keychain, never in the scenario file. Sent only to api.stlouisfed.org, over HTTPS." Sources that need no sign-in don't show this part.
- **Footer:** Test fetches the last year of readings without adding anything, using the sign-in as typed, and shows how many came, their span and the latest, with a small chart, or what went wrong. Cancel (Esc), and Add to *slot* (↩), Save when editing, or Add to slot *N* for a slot of its own. Add needs the source's required settings, and a sign-in when the source needs one. A sign-in typed in is saved to the Keychain when the feed is added.

**After adding:** the feed's line is written to `scenario.md`, the footer says "Fetching its readings…", and the Slot tab shows its progress. Readings appear as dots on the graph when it shows their value.

**Importing readings** (built in November 2026; DESIGN.md 14 and 15.3): for readings that aren't in a public source, such as a bank's statements, a meter or a spreadsheet.
- **Where:** **Import CSV…** and **Paste** in the Slot tab's Readings, beside Add a feed…. Import CSV… opens a file chooser over the panel; Paste reads text from the clipboard, such as two columns copied from a spreadsheet.
- **What it reads:** CSV, text split by tabs (from a spreadsheet) or by semicolons (European exports, with decimal commas). A first line without dates or numbers names the columns; otherwise they're "Column 1", "Column 2". Dates as feeds take them, plus day-first ones (`05.09.2026`, and `25/09/2026` when a day is above 12; otherwise slashed dates are month first). Numbers with symbols and separators (`$1,234.56`, `1 234,56 €`, `(12.00)` for a negative).
- **The import sheet** replaces the Slot tab's settings, as Refit does: "Import readings into Savings", where they're from, then menus for the **Dates** and **Values** columns, guessed (the column most often dates, a name like "Date" winning a tie; the first column of numbers, or one named like one of the slot's values), **Readings of** (the slot's values and parameters, when it has more than one; the one its graph shows to start), and **Called** (from the file's name: "bank_statements.csv" is "Bank statements"; "Pasted readings" for the clipboard).
- **The preview:** "24 readings from Jan 2020 to Dec 2021. The latest: $12,300.", with rows left out ("1 row has no date or number there, and is left out.") and dates that came twice (the last row for each counts) in `warning`, and where they'll go: "They'll be kept in scenario.md, under Savings." or "They'll be saved as readings/Savings-Statements.csv." Choices that give nothing say why instead ("Choose the column with the dates.").
- **Import** (⌘↩) adds them as one change that undo takes back: up to 100 readings in a `csv` block in `scenario.md`, more in a file in `readings/` named for the slot and the title, numbered if that's taken, linked with the title. The footer says "Imported 24 readings of balance into Savings. ⌘Z takes them out." **Cancel** (Esc) changes nothing. Focusing another slot or opening another tab closes the sheet.
- **Removing:** each of the slot's sources of readings has an × in the Readings section, feeds and imports alike. A file stays in `readings/`, so undo can bring it back.

**Single readings:** `reading 41,200` in the command bar adds a reading of the focused slot's value for today; `reading savings £41,200 on 2026-10-01` names the slot and the date, and `reading 21.5°C` checks the unit. A unit or currency must be the slot's ("Climate isn't in money."); a plain number for a percent is in percent. Single readings go in the slot's `csv` block in `scenario.md`, and one for a date and value already there replaces it ("Replaced a reading of balance…"). Each is an edit that undo takes back. The etf tool (`etf reading savings 41200 --of balance --at 2026-10-01`) and Shortcuts' Add Reading do the same (4.4).

### 5.11 Predict with and Refit

This is how the app chooses and fits the model behind a slot's projection (DESIGN.md, 8.4). There's no mockup yet. Both are built (October 2026).

**Predict with** is a popover from the Slot tab, 700 × 460, laid out like the model picker. For a slot with readings of one of its values, the Model row's name is a menu button: "Predict with Hold the latest ⌄".
- **The header:** "Predict Data with", the readings to fit and compare on (as Refit's, below), and **Use the best**, which chooses the model tagged Best once every score is in.
- **The list,** on the left: the slot's own model first under "This slot" (unless it's one of the Forecast models), then the Forecast models, then library models that have the same value, under their categories (DESIGN.md, 8.4). Each row has the model's name, its one-line description, and its score once it's worked out ("off by 2.13%", "off by 0.755 °C"), "…" until then, or "can't compare" when its values can't be compared with the readings. The best has a Best tag, and the slot's own model a tick.
- **Selecting** (hover, or ↑ and ↓): the graph shows the model's fitted line dashed, a screen to each side of the view, and its held-back test dotted (2.4). The card on the right shows its name, its score ("Off by 0.755 °C. How far its projections missed 1,164 readings they didn't see, made at three cut-offs and the points after them. The dotted line is its projection from Aug 2016."), and its values fitted to every reading ("Change per year 0.04251 °C"). Scores have three significant figures, so close ones can be told apart.
- **Choosing** (click, or ↩ with the card's **Use Trend line**): the slot gets that model with its fitted values, rounded to six significant figures, as one change that undo takes back. The footer says so: "Data now predicts with Trend line: Value in 2000 0.7304 °C, Change per year 0.04239 °C". Choosing the slot's own model writes its refitted values, as Refit does. **Cancel** (Esc) changes nothing.
- **At the bottom:** while it works, "Comparing 7 models…" with a spinner; with too few readings, why ("Comparing models needs more readings: at least 12 before the first cut-off, and 4 after each. Data has 15 in all."), and no scores. Then **Other model…**, which opens the model picker, and **Edit formula…**.
- **Closing:** Cancel, choosing, focusing another slot, opening Refit, or switching to the Event or Formula tab closes the menu, drops its previews and stops its work. Scores are kept, so opening it again shows them straight away.
- **Speed:** a few seconds for monthly readings over a century; about half a minute for 30 years of daily ones. Scores fill in as each model finishes, cheapest first, and the panel keeps scrolling.

**Refit…** opens a sheet in the side pane, in place of the Slot tab's settings. It's offered for a slot that runs and has readings of one of its values.
- **The title:** "Refit Debt", and "Fits values to Debt's readings. Nothing changes until you apply them."
- **What may change:** a box for each parameter and starting value without readings of its own, with its value now. The ones the model marks `fit` start ticked. A model with none marked starts with none ticked, and says "Tick the values to fit."
- **Which readings:** a menu of All readings, The last year, and The last 5, 10, 25 or 50 years, counted back from the latest reading. Earlier readings still correct the model; only their misses don't count. Readings from before the scenario's start count too (DESIGN.md, 8.4).
- **The fit** runs as soon as the sheet opens, and again when a box or the readings change. While it runs, the sheet says "Fitting…" with a spinner. The fit runs off the main thread and the engine's, so the panel keeps scrolling.
- **The result:** each value's change ("Growth per month 3% → 1.191%"), and the typical miss with the new values and with the old ones ("Misses the next reading by 0.5%, was 1.9%."). The graph shows the refitted line dashed, a screen to each side of the view, and asks again when scrolling goes further.
- **Apply** (⌘↩) makes the new values the slot's own, rounded to six significant figures, as one change that undo takes back. The footer says what changed: "Refitted Debt: Growth per month 3% → 1.191%". **Cancel** (Esc) leaves everything as it was.
- **No better fit:** when the fit can't improve on the current values, the sheet says "These values already fit best", and Apply is off.
- **Mistakes** show in red in place of the result, such as "Fitting needs at least 2 readings that follow an earlier one. Debt has 1."
- **Closing:** Cancel, focusing another slot, or switching to the Event or Formula tab closes the sheet and drops the fit and its dashed line. A fit still running is stopped.

**Command bar:** `refit` opens Refit for the focused slot, and `refit debt` for a slot by name or number. `predict` opens Predict with for the focused slot, and `predict data` for another. `predict data with trend line` opens it with that model selected, and `predict data with best` selects the best once the scores are in; ↩ then chooses it. Planned: sent from outside the app (`etf://`, the CLI), these will ask for confirmation, as other edits do.

### 5.12 Overlaying slots

Other slots can be drawn over the focused graph, each in its own color, to compare them on one plot. The clicks follow Finder's:

- **⌘-click** a chip, or a lane's name or graph: draw that slot over the graph, or take it off. The chip's menu has the same choice: Overlay on the Graph or Take Off the Graph. ⌃-click stays a right-click, as on any Mac.
- **⇧-click:** draw every slot from the focused one to the clicked one, by position, keeping any already shown.
- **A plain click** focuses that slot alone and takes the others off. The chip menu's Show Only This Slot does the same.
- **⌘-click on the focused slot** passes the focus to the slot added last, which takes over the axis, the events strip and the side pane. When it's the only line, nothing happens.
- **Focusing a slot that's on the graph** another way (1–8, `focus`, clicking a lane's graph to add an event) swaps it with the focused one, so the same lines stay and only the axis changes. Focusing one that isn't shown keeps the others.

**How they're drawn:**
- Under the focused line, a little thinner (1.75 points) and at 90%, so the focused slot stays on top. While a target is being dragged (5.2), they fade like the focused line.
- **The axis:** a slot with the same kind of value as the focused one (money in the same currency, temperatures, percents or plain numbers) shares its axis, and the axis widens to fit it. Any other slot is scaled to fit the graph on its own, says "own scale" after its name, and its help gives the scale: "Climate is a different kind of value, so it has its own scale: 0 °C at the bottom to 3 °C at the top".
- **The legend:** after the focused slot's name, a short line in each overlaid slot's color and its name. The model summary gives way when they need the room.
- **The cursor** puts a dot on each line in its color. Values are read from the lanes, which stay in place; an overlaid slot's lane name is picked out.
- Events, readings, previews and drift belong to the focused slot only.
- Snapshots (5.9) show the overlays and the legend.
- The overlays aren't saved with the scenario. A slot that's removed is taken off.

## 6. Menu bar item

- **Values:** the current scenario's values now and at a pinned date.
- **Actions:** Show panel, Copy snapshot, Add event at now.
- **Scenarios** (DESIGN.md, 15):
  - **Open Scenario…** picks a scenario's `.etf` folder, or the `scenario.md` in it. The one open now is saved and closed first. The panel's scenario menu (3) switches between the scenarios in the Scenarios folder, and makes new ones.
  - **Edit scenario.md** opens the file in the Mac's editor for Markdown, or TextEdit when there isn't one. Changes saved there show in the panel within a couple of seconds.
  - **Show Scenario in Finder** and **Open Scenarios Folder**.
  - A scenario that can't be opened says why, with Try Again, Edit scenario.md and Cancel (Quit when nothing else is open).
- **Scripts:** Open Script Libraries Folder (made if it isn't there) and Reload Script Libraries, which loads every script again with the folder's current files.
- **Feeds:** Refresh Data Feeds checks every feed in the scenario for new readings now (5.10).
- **Status:** controller and paired-device status lines.
- **Also:** Settings… (⌘,, which also works while the panel is in front) and Quit.
- **Icon:** monochrome, so it works in light and dark menu bars.

## 7. Settings

A window with groups of settings in a list on the left and the chosen group's settings on the right, as in the Mac's System Settings. It opens from the menu bar item's Settings…, ⌘, while the panel is in front, or the link `etf://settings` (`?page=` `general`, `appearance`, `mouse`, `shortcuts`, `notifications`, `feeds`, `devices` or `privacy` opens a group). It floats with the panel so it isn't hidden behind it, and remembers the group shown last. It's drawn in the Mac's own look, not the panel's, and stays the same size whatever text size is chosen. Every setting takes effect at once and is remembered.

**General**
- **Open Edit The Future when you log in**, through the Mac's Login Items. When the Mac wants it approved there, a button opens Login Items.
- **Dates:** "15 Mar 2031" or "Mar 15, 2031", on the graph, in readouts and in messages. Date fields follow the Mac's region settings.
- **New scenarios:** the currency, number style and exchange rates that New Scenario… starts with, each "The open scenario's" unless chosen. A copy always starts as the scenario it copies.

**Appearance**
- **Theme:** Dark (the panel's own look), Light, or Match the Mac. The panel window takes the theme's appearance, so the formula editor, menus and date fields match, and a light panel blurs with a light material.
- **Increase contrast:** secondary text nearer the main text, and stronger hairlines, borders, grid lines and the now line (`FutureStyle.increasingContrast`). The Mac's own Increase Contrast turns it on too, and the setting says so.
- **Thicker lines on the graphs:** the lines and readings drawn 1.75 times as thick.
- **Font:** System, System Rounded, System Serif, or any font installed on the Mac. Formulas and scripts stay monospaced. A chosen font that's no longer installed is shown as "(not installed)", and the panel uses the system font.
- **Text size:** a slider from 10 to 32 points, 13 being standard. Everything in the panel is sized against it, so one setting makes it all larger: names, values, buttons, menus, the graph's columns and rows, and the side pane (DESIGN.md 2.1). The panel changes as the slider moves. In the panel, ⌘+ and ⌘− change it a point at a time and say the new size in the footer, and ⌘0 puts it back.
- **Use the Standard Look** puts all of these back.
- **Preview:** a few lines of the panel and a line on a graph, in the chosen theme, font, size, contrast and thickness.

**Mouse and Trackpad**
- **Mouse wheels over the graph:** Find out automatically (4.1), Vertical and horizontal wheels, or One wheel, each with a line on what the wheels then do. Under Find out automatically, it says whether a horizontal wheel has been found, with Forget It to go back to one wheel until one turns again.
- **Speed:** sliders for moving through time and for zooming, from a quarter of the designed speed to four times it, for wheels and swipes alike; pinches follow the fingers. **Reverse the horizontal wheel** turns a mouse's horizontal wheel the other way (not with One wheel). Use Standard Speeds puts them back.
- **Trackpad and Magic Mouse:** how swipes and pinches move through time and zoom.

**Shortcuts**
- Three groups, each shortcut with a button showing it: **From any app** (the three in 4.2), **In the panel** (command bar, Slot and Formula tabs, copy the data, text size) and **Over the graph** (moving the cursor, Now, add an event, zoom). Click a button, then type the new shortcut, and Esc leaves it as it was. One from any app needs ⌃, ⌥ or ⌘, so it doesn't take a key from every app; in the panel and over the graph any key will do (4.1). While one is being typed, the app lets its shortcuts from any app go, so typing the old one records it rather than doing it. ⓧ turns a shortcut off. Giving one action another's keys takes them off the other, whichever group it's in. A shortcut the Mac won't give the app, usually because another app has it, says so in orange. The menu bar item's titles show the shortcuts as they are.
- A list of the keys that stay the same (⌘C, ⌘Z, ⇧⌘Z, ⌘,, Esc, ⌘↩, ↑ ↓, 1–8), and **Use Standard Shortcuts**. Typing one of the Mac's own keys, such as ⌘C, says it's always Copy and records nothing.

**Notifications**
- **Notify me when readings drift away from a model while the panel is hidden** (5.6), on to start with. The drift pill shows in the panel either way. When the Mac has notifications for the app turned off, it says so, with a button to the Mac's Notifications settings.

**Data Feeds**
- **Live exchange rates:** how often they're checked, from every 10 minutes to once a day, with what Open Exchange Rates' plans allow: its free plan's 1,000 requests a month covers checking every hour. A new choice applies from the last check.
- Where each feed's own Check for new is, and Refresh Data Feeds.

**Paired Devices** (DESIGN.md 7)
- What pairing is for: an Intel Mac can't run Apple's language model, so a paired iPhone 15 Pro or later reads events typed in plain language (4.1).
- **Paired devices:** each with its name, a dot for whether it's on this network now, when it was paired, and Unpair…, which asks first and says the Mac forgets its key.
- **Pair a device:** Pair a Device… looks for devices on the network that are ready to pair, with a line on how to make the iPhone ready, and lists them with Pair. Pairing asks for the six-digit code the other device shows ("If the codes differ, choose Cancel"), then says it's paired and how to try it, or why it failed, with Try Again. The box is sized for its tallest step, so the window doesn't move between them.
- Nothing touches the network until a device is paired or being paired, so the Mac's Local Network prompt waits until then.
- Without an iPhone, `swift run etf-remote lend` is a stand-in lender on the same Mac, which reads by simple rules (DESIGN.md 7).

**Privacy and Security**
- **Ask before running their scripts and fetching their data feeds**, for scenarios from elsewhere, on to start with. A scenario counts as from elsewhere when the Mac marks its folder or `scenario.md` as downloaded: from a browser, Mail, Messages or AirDrop. Scenarios made on this Mac never are.
- Such a scenario opens with its script slots paused ("This scenario came from elsewhere, so its scripts wait until you allow them"), not even loaded, and its feeds not fetched. Formulas and modules run as usual. A banner under the panel's header says what's waiting and why, with Not Now and Allow. Not Now puts the banner away and leaves them waiting; the scenario menu then has Allow Scripts and Feeds. Allowing runs them and remembers the scenario by its folder, which a rename carries along.
- **Allowed:** the scenarios allowed so far, each with Forget, to ask again the next time it opens.

Groups still to come: Controllers and devices, and Plug-ins.

**Controllers and devices** shows:
- each connected controller, with its profile, mapping table, encoder format, a LED-colors toggle and Learn controls
- once there's more than one thing to borrow, a toggle per capability for each paired device: natural-language events, Health readings, use as a controller (today a Mac borrows only plain-language reading)

## 8. iPad

- **Layout:** the same as the Mac, full screen or in a Stage Manager window. Touch targets are at least 44 pt.
- **Touch:** one finger scrubs; two fingers pan and pinch.
- **Pencil tools:** Sketch target, Place event, Erase. Pencil hover (on supported models) moves the cursor without touching.
- **Sketch flow:**
  1. Draw the path you want after now.
  2. The fit card lists the events that follow it and how closely ("Stays within 3% of your line").
  3. Adjust or add the events.
- **Keyboard:** with a keyboard attached, the Mac shortcuts apply.

## 9. iPhone app

A full editor of scenarios, not a viewer: the Mac's panes, laid out for one hand. Its code is in `Apps/iOS` (the app's shell) and `FutureUI` (`PhoneView.swift`, `PhoneScenarios.swift`), and it reuses the Mac's editors.

- **Header:** the scenario's name (tap for the scenario list), undo, redo, and a "…" menu with the focused slot's settings, Edit Formula (or Script), and Lend to Mac.
- **Slot chips** across the top, numbered as on the Mac, with an empty chip for the next free slot. A chip's menu has the same choices as a lane's on the Mac.
- **Readout:** a large readout at the cursor: date, value, and where the value came from (model, reading, a band). "Now" puts the cursor back on today.
- **Graph:** the Mac's focused graph, in a compact layout (a narrow label column and no value column).
  - A finger in the plot scrubs the cursor, with a haptic tick at each year.
  - A drag on the axis or the events strip pans; a pinch zooms.
  - Tapping a diamond opens its event for editing.
- **Event chips:** "+ Event", then a chip for each of the focused slot's own events in view (generated ones are left out). Tapping a chip edits it.
- **Other slots:** a list of lanes with sparklines and their values at the cursor. Tapping one focuses it.
- **Ask bar** at the bottom: the Mac footer's plain-language field. Dictation is the keyboard's microphone. Readings use this iPhone's model where it has one (section 7 of DESIGN.md), and the result shows above the field as the Mac's does.
- **Sheets:** the Mac's side panes, each in a sheet with Done:
  - the Event tab (half height, growing to full), which closes once the event is added, saved or deleted;
  - the Slot tab, whose "Edit formula…" opens the formula editor inside the sheet, with Back to the slot;
  - the formula editor: a monospaced text view with the Mac's highlighting and its diagnoses underlined, and the function chips. There's no completion list yet.
- **Scenarios:** the list of scenarios in the app's Documents folder (visible in Files, under On My iPhone › Edit The Future › Scenarios), with New, Duplicate and Edit, each opening the Mac's scenario form. Scripts and feeds wait for "Allow Scripts and Feeds", as on the Mac. Python isn't offered on iOS.
- **Lend to Mac:** a full-screen state that keeps the phone awake while it serves paired Macs, made for StandBy on a charger (DESIGN.md, section 7).
  - Its heading says what's happening: "Pair with a Mac", "Lending", or "Nothing to lend" with the reason Apple Intelligence isn't available.
  - "Pair with a Mac" waits for a Mac's request. The request shows the six-digit code the Mac also shows, with Allow and Don't Allow.
  - Below: the paired Macs, each with Forget… (asked first), and the last 20 readings done for them.
  - The phone lends whenever the app is open with a Mac paired, not only on this screen. iOS stops it soon after the app leaves the screen.

## 10. iPhone and iPad system surfaces

| Surface | Content |
|---|---|
| Small widget | One slot now, with a sparkline |
| Medium widget | One slot at a target date, with its band |
| Large widget | Three lanes and a now line |
| Lock Screen widgets | Circular: one value. Rectangular: value plus a mini chart |
| Live Activity | A tracked process (fermentation, a savings goal) with progress, and drift when it's off the model |
| Siri / Shortcuts / Spotlight | App Intents answers with a snippet chart ("What will my savings be in 2030?") |
| Control Center / Action button | Open the app, add an event, copy a snapshot |

## 11. Accessibility

- **VoiceOver:**
  - The focused graph exposes an audio graph and chart summary (`AXChartDescriptor`).
  - Lanes read as "Savings, 96,420 dollars at January 2030".
  - The cursor moves with the VoiceOver rotor by step or by year.
- **Keyboard:** everything is reachable; focus rings are visible on the dark material.
- **Contrast:** the opacity slider stops at 60%. Below 80%, labels get a subtle backing so text stays at 4.5:1 over bright windows.
- **System settings:** Reduce Transparency makes the panel opaque. Increase Contrast strengthens secondary text, hairlines and grid lines, as the Increase contrast setting does (section 7). Reduce Motion removes the panel and toast animations.
- **Larger text and lines:** one text size grows everything in the panel, ⌘+ and ⌘− step it, and the graphs' lines can be drawn thicker (section 7).
- **Dynamic Type** on iPad and iPhone; widgets use the system text styles.
- **Color:** never the only cue (section 1, principle 5).

## 12. Implementation notes

- **Mac shell:**
  - an `NSPanel` subclass hosting `NSHostingView`
  - an `NSStatusItem` for the menu bar item
  - global hot-keys with Carbon `RegisterEventHotKey`; peek handles key-down and key-up separately
- **Plots:** drawn with SwiftUI `Canvas`, one path per line (`PlotCanvas`).
  - M1 first used Swift Charts with one `LineMark` per data point. Profiling showed 80% of each frame going to Charts' generic view-graph work: 40–100 ms per frame for a few thousand marks. A path per line costs well under a millisecond.
  - Points that land in the same pixel column are reduced to that column's first, lowest, highest and last values, so a century of daily data still draws only a few thousand points.
  - Axis labels and the events strip are drawn in a `Canvas` too, which keeps the number of SwiftUI views small. So a click on the strip is matched to a diamond by its position (`EventsStrip.editableEvent`). The pointing hand comes from clear views over the diamonds with SwiftUI's link pointer style (`DiamondHotspots`). Setting `NSCursor` from a hover handler flickered between the hand and the arrow, because SwiftUI's hosting view sets the pointer itself on every mouse move.
  - **Huge numbers:** the timeline goes on forever, so compounding values eventually outgrow every number. From 10¹⁵ up, values show in scientific notation ("$1.14e28"). Values that overflow show as "∞", and the line breaks where they start. Ranges and tick steps are clamped to ±10³⁰⁰ so they stay finite. (Converting a label past Int.max to a whole number crashed the app.)
- **State and redrawing:**
  - One `@Observable` store per scenario. Views read only what they draw, so SwiftUI redraws only what changed.
    - `timelineState()`: the plots, axes and events. It doesn't read the cursor.
    - `cursorState()`: the readout, each lane's value, and the cursor line and dot, drawn as small shape views on top.
    - `statusText()`: the footer.
    - The add-event pane reads the draft, and only its effect box reads the cursor.
  - Never assign an `@Observable` property its current value. Even setting `nil` to `nil` redraws every view that reads it.
  - **The pointer and the cursor** (5.1): the timeline's hover handler passes the pointer to `ScenarioStore.pointerHovered(at:fraction:)`, which decides whether the cursor follows. `show`, `jumpToNow` and `moveCursor` set `pointerHold` to wait: the next hover report says where the pointer rests, and reports from there are ignored until the pointer moves. The pointer's place is `NSEvent.mouseLocation` on screen, not the hover's own location, which also changes when the timeline shifts under a still pointer (the side pane is wider on some tabs).
  - The store never computes. It asks `ScenarioEngine` (an actor on its own thread) for the visible range and draws the latest results it has. Past the end of those results, lines stop and readouts show "…" until the rest arrives (DESIGN.md, 4.8).
- **Easing scales** (2.4): `TimelineRows` keeps a `ScaleEasing`, which holds a motion for each graph's range (`ScaleKey`: the graph and the kind of value). Its body sets the targets from the timeline state. While any range is moving, a `TimelineView` behind the rows advances `ScaleEasing.time` once a frame, and a task stops it when the last motion ends. `time` is the easing's only observed property, and only the views that draw a range read it: those inside `Eased` (the y axis, the focused graph, the target's overlays, the cursor) and `LanePlot`. So, as with the cursor, only they redraw each frame. The store isn't involved: it still says only where each range is going.
  - **Cost:** an eased frame took 3.7 ms of main-thread time in a release build on the 2017 iMac Pro, offscreen, with seven lanes: about a fifth of a core for the second a change lasts, and nothing at rest. Rebuilding every row each frame, as a first version did, took 9.4 ms.
- **Settings** (7): each group's settings are an `@Observable` object that keeps itself in the app's defaults (`EditTheFuture.settings.…`), with setters that do nothing when the value is unchanged:
  - in `FutureUI`: `AppearanceSettings` (theme, contrast, lines, font and text size, which make a `FutureStyle`), `TimelineWheel` (the wheels' mode, speeds and reversing) and `ShortcutSettings` (with `GlobalShortcut` and the recorder);
  - in `FutureFiles`: `ScenarioTrust` (asking first, the allowed folders, and `cameFromElsewhere`, which reads the quarantine mark), given to `ScenarioDocument.open`;
  - in the app: `AppSettings` (dates, new scenarios, drift notifications, the live rates' interval) and `LoginItem` (`SMAppService.mainApp`).

  The app owns one of each, so every panel and the Settings window share them. `SettingsView` takes a list of `SettingsPage`s: `FutureUI` makes Appearance, Mouse and Shortcuts (`.appearance(_:)` and the like), and the app adds General, Notifications, Data Feeds and Privacy and Security. `StyledPanel` applies the style around `PanelView`, reading the Mac's light or dark and Increase Contrast from the environment, and tells `PanelController` which it is for the blur's material; `PanelController` sets the window's appearance from the theme. The app registers its hot-keys again whenever `ShortcutSettings` changes, lets them go while one is recorded, and records refusals in `unavailable`.
  - The opacity and blur are kept by the panel itself (`PanelView.opacityKey`, `.blurKey`): it saves them when they change, and `PanelView.restoreLook(of:)` puts them back before it's first drawn.
  - Dates: `DateText.monthFirst` is set by `AppSettings`, and `ScenarioStore.redrawDates()` draws them again.
  - Holding: `ScenarioStore(…, holdsScripts:)` leaves script slots unbuilt (`assemble` skips them, since loading a script runs its top level) and paused with `TrustRequest.heldReason`; `requestTrust()` raises the banner, or lets go when there's nothing to hold. `allowHeldScenario()` builds the slots again and calls `onAllowHeld`, where the document remembers the scenario and starts its feeds.
- **Overlays** (5.12): the store keeps `overlaidIDs`, slot ids in the order they were added, never the focused one. `select(index:click:)` takes a `SlotClick` (`.only`, `.toggle`, `.range`), which views read from the keys held (`SlotClick.current`, from `NSEvent.modifierFlags`). `timelineState()` gives each an `OverlayState` with the range it's drawn over (`ValueStyle.sharesAxis`), and `PlotSeries.domain` lets a line use its own range. `cursorState()` gives their values at the cursor in `overlayValues`, for the dots.
- **Slots** (5.7):
  - The store keeps each slot as a plain record: its position, name, model source, its own values, display settings, events and rules. Every change to slots replaces the whole list, so undo puts the old list back.
  - Before anything reaches the engine, the store compiles each model and checks how the slots read each other (`Wiring.check`, DESIGN.md 5.9). Slots that can't run are paused, not dropped.
  - The engine gets the whole layout. When only models or values changed, it swaps just those models, and only those slots and the slots that read them are recomputed. Adding, removing, moving or renaming rebuilds the scenario.
  - The latest results follow their slots when the list changes, so lines stay on screen until the engine has new ones.
  - **Models:** a slot's model is any `AuthoredModel`, a `FormulaModel` or a `ScriptModel`; `SlotConfig.makeModel` builds the right one from its kind.
  - **Errors while computing:** errors a slot raises come back with each fetch as a `SlotFailure`, and the store keeps them by slot (`slotFailures`). A preview's error comes back with the preview, and the Formula tab adds it to the draft's check.
  - The formula editor is an `NSTextView` (TextKit 1) with an `NSRulerView` for line numbers. `FormulaHighlighter` colours the whole text after each change, or `ScriptHighlighter` for scripts. Formulas and scripts are short enough that this costs nothing noticeable.
  - The completion list is the app's own SwiftUI overlay, driven by the text view's keys. AppKit's built-in completion puts the selected word in when you type on, and opens on Esc, which isn't what a formula wants.
  - Sliders don't use SwiftUI's `step`: on the Mac it draws a tick mark per step, and a range of 10,000 steps took 16 seconds to draw. The value is snapped to the step instead.
- **Importing readings** (5.10):
  - `ImportTable` (`FutureFeeds/ReadingImport.swift`) splits the text (`CSVReadings.table` with a separator), decides whether the first line names the columns, guesses the date and value columns from the first 500 rows, and turns a pair of columns into readings, working out day-first dates and decimal commas per column. Dates written with marks or words are preferred, since a column of amounts like 1500 also reads as years.
  - `ReadingsImport.swift` keeps the sheet's state (`ScenarioStore.readingImport`, a `ReadingImportState`) and the table (`importTable`). A file is read and split off the main thread (`importReadings(from:slotAt:)`); text from the clipboard is split straight away. `ImportSheet` draws it.
  - Importing appends a source to the slot's `SlotReadings` with its readings already in it, through `applySlotChange`, so undo and redo work as for any slot change. A large set's file is written to `ScenarioStore.scenarioFolder` (the document's folder, nil in tests without one, when everything goes in `scenario.md`) before the change, so the file is there when `scenario.md` is saved and read.
  - `addReading` puts single readings in the slot's first `csv` block, making one if needed. `removeReadingSource` takes out any source; `removeFeed` uses it.
- **Feeds** (5.10, DESIGN.md 15.8):
  - The store keeps each slot's readings by source (`SlotReadings.parts`), so a feed's new readings replace only its own. They reach the engine as a readings change (`ScenarioEngine.Mutation.readings`), not a layout, and aren't an edit.
  - `FeedCenter` belongs to the `ScenarioDocument`. It keeps each feed's state in `store.feedStatuses`, by slot and what the feed fetches (`FeedKey`), which the Slot tab reads.
  - The focused graph's readings are turned into samples once per readings set and variable (`readingSamples`), not every frame.
  - **Before the start** (5.1): `ScenarioStore.earliest` is how far back the view and cursor reach. It's worked out again whenever slots or readings change, and the view and cursor are moved within it. `PlotCanvas.modelStart` shades the plot before the start and draws the dashed line; `StartLabel` places the label (`trailingEdge`). Fetches still begin at the start, since the engine has nothing before it.
  - The setup screen's sign-in section avoids a segmented control: with four kinds it was wider than the pane and pushed the popover's columns off its edges.
- **Refit** (5.11, DESIGN.md 8.4):
  - `Refitting.swift` keeps the sheet's state (`ScenarioStore.refit`, a `RefitState`) and which slots can be refitted (`refittable`, kept up to date as slots and readings change). `RefitSheet` draws it.
  - A fit asks the engine for a copy of the slot through the engine's queue (`copyForFitting`), so the copy follows every edit before it. It then runs `SlotCopy.fit` in a detached task, with a `CancelFlag` it checks before each try. Answers from a fit that was stopped or replaced are ignored (`refitSequence`).
  - The dashed line is a slot preview, as for sliders and formulas (`parameterPreview`), with the fitted values as the slot's own.
  - `timelineState()` reads `parameterPreview` every time. It used to read it only when `previewSlot` (not observed) named the focused slot, so a preview that arrived later, like Refit's, didn't redraw the graph until something else did.
- **Predict with** (5.11, DESIGN.md 8.4):
  - `Predicting.swift` keeps the menu's state (`ScenarioStore.predict`, a `PredictState`) and the held-back line (`heldBack`, observed on its own so scores filling in don't redraw the graph). `PredictMenu` draws it. `ForecastModels.swift` writes the Forecast models around a value and makes their first guesses.
  - Opening works out the menu's models on the main thread (parsing a few formulas). Scoring asks the engine for a copy of the slot, as Refit does, then scores one model at a time in a detached task with `SlotCopy.replacingModel` and `score`. Answers from work that was stopped or replaced are ignored (`predictSequence`).
  - Scores are kept by model, values, readings, start and readings chosen (`predictScores`), and why a slot's models can't be compared, the same way (`predictProblems`).
  - The ranking is `PredictState.best(of:)`, so it can be tested without scoring anything.
  - `etf-bench predict readings.csv [start …] [step day|week|month|year] [since …]` scores the Forecast models on a feed's saved readings, as the menu does, and times each.
- **Drift alerts** (5.6, DESIGN.md 8.2):
  - `Drifting.swift` keeps the alerts (`ScenarioStore.drifts`, observed) and each slot's last check with what it depended on (`driftChecked`: the model and values, readings, events and start, and the store's revision for slots that read others or convert money).
  - `scheduleDriftCheck` runs after slots or readings change, and on opening, after `driftDelay` (0.8 seconds) so a feed's fetches for several slots make one check. A newer request cancels the one before (`driftSequence`, a `CancelFlag`). Each slot is copied through the engine's queue, as for Refit, and `SlotCopy.drift` runs in a detached task.
  - `timelineState()` puts the focused slot's alert in `FocusedSlotState.drift` (a `DriftMark`, its band included in the graph's range) and each lane's in `LaneState.drift`. `PlotCanvas` fills the band (`PlotBand`); `DriftPill` places the pill.
  - `onDrift` passes on each new alert once (`driftNotified`). The Mac app's `DriftNotifier` sends a notification when the panel is hidden, keeps which it sent in its defaults (`drift.notified`, the last 200), and opens Refit when one is clicked, finding the slot by its name in the scenario that sent it.
  - `etf-bench predict` also prints each Forecast model's drift check, with its fitted values, and how long it took.
- **Drag the future** (5.2, DESIGN.md 8.1):
  - `DragTheFuture.swift` keeps the target (`ScenarioStore.goal`, a `GoalState`), works out the card's choices, the changes to try (`requestGoalSolve`) and the fixes from what the engine found (`receiveGoal`), and draws the target (`GoalMark` in `FocusedSlotState.goal`). `GoalViews.swift` has `GoalOverlay` (target, label, bracket, dot), `GoalHandle` (the grab handle and its drag) and `GoalCard`.
  - `GoalHandle` reads the cursor (`CursorSource`), so it redraws as the pointer moves while the graph under it doesn't. Its drag measures in the panel's coordinate space and turns the vertical move into a value with the graph's range, which `goalDomain` holds still while dragging.
  - The engine's `solveGoal` runs `Scenario.solve` for each change in turn, then reads each fix's line with its event in, and takes it out again. Goal requests replace one another in the store's queue, like fetches; one that has started runs to the end, and an answer for an older target or revision is ignored (`goalSequence`).
  - The Mac panel sends Esc (`onEscape`), ⌘↩ (`onCommandReturn`) and ↑ ↓ to the target while one is set.
- **Scenario menu** (3, DESIGN.md 15.1):
  - The menu is an `NSMenu` (`ScenarioMenu`), built each time the name is clicked and popped up under it from a plain view behind the button (`MenuAnchorView`). A SwiftUI `Menu` gives no moment to read the folder again as it opens.
  - What it needs from the app comes in `PanelActions.scenarios` (`ScenarioMenuActions`): the Scenarios folder, the open scenario, saving it, opening another, Show in Finder and Open Other…. Without them the name is plain text, as in tests and benchmarks.
  - The form's state is `ScenarioStore.scenarioForm` (a `ScenarioForm`), so tests can open, fill and submit it (`submitScenarioForm`). `ScenarioFormView` draws it in a popover from the name.
  - Edit's Save is `applySettingsChange`, an undo record of its own (`.settings`) holding the old and new name, start, seed and currency. A new start or seed rebuilds the engine's scenario with the slots as they are (`rebuild`), the same way reading a new start from the file does, but undo isn't cleared. A new currency only builds the slots' descriptions again (`refreshSlots`); nothing is computed again.
  - The form's currency is always a choice. Picking the one a file leaves unsaid (US dollars) keeps the heading as it was (`currencySetting(for:)`), so opening Edit and saving changes nothing.
- **Currencies** (3, 5.7, DESIGN.md 15.2):
  - `Currency` (`FutureEngine`) is an ISO 4217 code with a symbol, a name and a plural. `Currency.common` is the menus' list; any other code works, written with its code ("HNL 1,200"). `named` reads a code, symbol or word, `answers(to:)` checks typed text against a currency, and `split` takes a currency off typed text. The command bar, the Slot tab's fields, the Event tab and `FileNumber` all read amounts through it.
  - `ValueFormat` is still the kind of value, as the Format menu and `as` say it. `ValueStyle` is a format with a currency and does the writing (`full`, `axis`), so nothing can write money without saying which currency. `SlotInfo.currency` is the slot's own (`SlotConfig.currency`), else the scenario's (`ScenarioStore.currencySetting`, US dollars when nil), worked out in `assemble`; `SlotInfo.style` and `SlotValue.currency` carry it to the views.
  - Each currency has a symbol that tells it apart ("CA$", "CN¥", "SEK") and a local one ("$", "¥", "kr"), with its own style (`Currency.regional`, a `MoneyWriting`). Styles come from the currency, not the Mac's region, so a file reads the same on every Mac. `ScenarioStore.writings` picks each slot's: its currency's own, with the symbol that tells it apart when another currency in the scenario shares its local one, or the scenario's `numbers:` style.
  - `ValueStyle` writes numbers the app's own way first ("1,234.5"), then `NumberStyle.localize` swaps the separators, and `MoneyWriting.amount` places the symbol with a space that doesn't break. `NumberStyle.normalize` reads typed numbers back; the command bar, the Slot tab's fields and the Event tab all go through it.
- **Exchange rates** (3, 5.7, DESIGN.md 5.11):
  - `ScenarioStore.assemble` takes the scenario's money settings (`ScenarioMoney`) and works out each slot's conversions, and whether it waits for rates, which goes through `Wiring.check` as a slot that can't run so its readers wait too. `SlotSetup.currency` tells the engine each slot's currency, nil when converting is off.
  - `receiveExchangeRates` sends new rates to the engine (`.rates`), and builds the slots again only when one starts or stops waiting. Slots going from waiting to running rebuild the engine's scenario, as unpausing does; the copy in `readings/` is read with the scenario (`ScenarioDocument.load`), so that only happens the first time a currency is needed.
  - `RateCenter`, owned by `ScenarioDocument` like `FeedCenter`, reads the copies, fetches what's due one fetch at a time, and remembers which currencies each fetch asked for, so a currency still missing afterwards waits for the next fetch that's due.
  - The form's App ID is looked up in the Keychain only once live rates are chosen (`checkForAppID`), so tests never touch it.
  - New and Duplicate write the folder off the main thread (`ScenarioLibrary.createBlank`, `duplicate`), then ask the app to open it.
- **Requests from outside** (4.4, DESIGN.md 10.3 and 10.4):
  - `OutsideRequests.swift` extends the store: `answer(_:)` for questions, `addEvent`, `describe`, `goto`, `addModel`, `removeSlot`, `undoForReply` and `redoForReply`. Each returns a `Reply`.
  - Values are read through the engine's queue (`ScenarioStore.read`, `ScenarioEngine.read`), after anything already queued. `Scenario.point` gives the slot's last step at or before a date, with its time.
  - Commands that reuse the command bar run its action and answer with what the store said (`replying`): `messageCount` tells whether a message came, and the reply waits until the engine is idle, so `goto savings £1m` answers with where it found it.
  - `CommandRouter.perform` answers every command with a `Reply`. `Outside` (in the app) holds requests until a scenario is open, then sends them to the router of the one that's open. It also tells Siri and Spotlight when the slots' names change.
  - The snippet's line (`SnippetLine`) leaves out values that aren't finite and scales with `ScenarioStore.laneDomain`.
- **Measuring:** `swift run -c release etf-bench` times the engine, the panel state, and real SwiftUI frames while scrolling, zooming and moving the cursor. It reports main-thread CPU time as well as wall time. `etf-bench flick [frames]` replays zooming all the way out and flicking far into the future, and `etf-bench far [year]` times the engine computing that far. `etf-bench loop`, `engine-loop` and `cursor-loop [scroll|preview]` run long enough to profile with `sample` or Instruments.
- **Snapshots:**
  - `ImageRenderer` renders a chrome-free snapshot view to PNG and PDF.
  - `NSPasteboard.writeObjects` writes several types at once; `Transferable` handles drag-out.
- **iOS:**
  - WidgetKit and App Intents for widgets, Siri, Shortcuts and Controls; ActivityKit for Live Activities.
  - Pencil strokes come from PencilKit (`PKCanvasView` over the graph), sampled into target points for the fit.

## 13. Open questions

- A light theme. The translucent dark panel suits most use, but some people work in bright apps all day.
- Comparing branches: ghost lines plus a difference lane? Needs its own artboard.
- Showing more than one bank at once, perhaps a compact overview strip.
- Overlaid slots on their own scale (5.12) have no axis labels; their values are read from their lanes. Would a second axis on the right, for one such slot, be worth the room?
- Before the start, the lanes are empty until readings in the lanes are built (section 3). Should a lane show its slot's reading at the cursor there, rather than "—"?
- The widest view is 80 years, so a feed going back to 1850 can't be seen all at once. Should the widest view reach to the earliest reading?
- The pairing flow and "Lend to Mac" screens on iPhone.
