# Routine V3 — design rules (premium, Apple-native)

Goal: the app should feel like something Apple shipped. Calm, premium, easy, productive.
Reference apps: Apple Fitness (rings, black, big rounded numbers), Health (summary cards),
Reminders (tick rows), Settings (grouped lists), Screen Time (charts).
The user's words: "premium, not like a 10-year-old playing with seven colours".

## Non-negotiable: data safety
- Do NOT change anything in `RoutineV3/Model/` (Store, JSONValue, Dates, Game, History, AutoBackup):
  no new/renamed JSON keys, no format change, no change to score / XP / streak / boss formulas.
- Keep every Store write call (`setNum`, `setValue`, `setFlag`, `setStr`, `setSetting`, helpers like
  `setPrio`, `playToggleWorkout`, …) exactly as it behaves today. You restyle and re-arrange UI only.
- Every value the user can see or edit today must still be reachable after your change (it may move
  behind a tap, into a sheet, or into a list — never delete a feature or a field).

## Tokens (`Views/Theme.swift`)
- Background `T.bg` (true black). Cards `T.surface` (#1C1C1E). Fills inside cards, tracks, inputs
  `T.surface2`. Pressed/selected fill `T.surface3`.
- **No outlines.** Remove every `.stroke(...)`, `.strokeBorder(...)` and coloured `.overlay` border on
  cards, chips, buttons, inputs. `T.line` is only for separators and chart grid lines.
- Corners: `RoundedRectangle(cornerRadius: T.radius, style: .continuous)` for cards (20),
  `T.radiusSmall` (12) for buttons/inputs/inner tiles. Always `style: .continuous`.
- Colour discipline:
  - `T.accent` (yellow) only for: the primary action of an area, progress fills, the current /
    selected thing. Never as card background, border, or glow.
  - Meaning colours: `T.good` done / on target, `T.bad` over limit / penalty, `T.warn` at risk.
  - Category colours (`T.grow`, `T.brand`, `T.pages`, `blockColor(_:)`) only inside charts, the plan
    bar, legends, and small dots/icons.
  - No gradients, glows, coloured shadows, tinted card backgrounds. At most accent + one meaning
    colour per card.

## Type
- System font only (the old Anton poster font is retired). `T.display(size)` = SF Pro bold;
  `T.number(size)` = SF Pro Rounded for big figures (scores, money, hours) like Apple Fitness;
  `T.body(size, weight)` maps to Dynamic Type text styles. Prefer text styles directly:
  `.system(.title2, weight: .bold)`, `.headline`, `.subheadline`, `.footnote`, `.caption`.
- Sentence case everywhere. No ALL CAPS, no `.tracking`, no `.uppercased()` on labels.
- Secondary text `T.muted`; tertiary `T.dim`. Numbers `.monospacedDigit()`; animate changing numbers
  with `.contentTransition(.numericText())`.

## Layout
- Each tab: `NavigationStack` → `ScrollView` with a large title (`.navigationTitle("Today")`,
  `.navigationBarTitleDisplayMode(.large)`), secondary actions as toolbar buttons (SF Symbols).
  No custom top headers / status-bar strips.
- Horizontal padding 16. 24 pt between sections, 12 inside cards.
- Section titles outside cards with `SectionHeader("Title") { trailing }` (title3 bold, like iOS).
- Settings, targets, editors, long lists: `List`/`Form` with `.listStyle(.insetGrouped)`,
  `.scrollContentBackground(.hidden)`, rows on `T.surface`. Tap targets ≥ 44 pt.
- One primary action per area: `.buttonStyle(PrimaryButtonStyle())`. Others:
  `SecondaryButtonStyle()`, plain text buttons in `T.accent`, or toolbar icons.
- Filter chips: capsule; selected = `T.fg` fill + black text; unselected = `T.surface2` + white text.
  Where 2–4 options switch a view, prefer native `Picker(...).pickerStyle(.segmented)`.
- Toggles: native `Toggle`, `.tint(T.good)`.
- Copy: one short line under a title at most. Longer explanations go behind an `info.circle`
  button (popover or sheet). Plain, short words.
- SF Symbols for icons, `.symbolRenderingMode(.hierarchical)` when coloured.

## Motion and feel
- Springs: `.spring(response: 0.35, dampingFraction: 0.85)`. No shaking, flashing, bouncing loops.
- Haptics: `Haptic.tap()` on logs, `Haptic.success()` when something is completed.
- Confetti only for big wins: level up, boss defeated, an S-rank day. Everything else: haptic + a
  ring/bar filling.
- Sheets: `.presentationDetents([.medium, .large])` where it fits, `.presentationDragIndicator(.visible)`,
  system sheet background.

## Charts
- Keep all data and the tap-to-see-value callouts. Minimal axes, grid lines `T.line` at 0.5–1 pt,
  rounded bar tops, one colour per series. Callouts: material/`T.surface2` card, no coloured border.

## Build rules for parallel work
- Only edit files you own. If the build fails in a file you don't own, someone else is mid-edit:
  wait a minute and rebuild; never "fix" another owner's file.
- Shared components (`Views/Components.swift`, `Views/Theme.swift`, `Views/ChartTips.swift`): keep
  every existing type name and init signature; visual changes only, by their owner.
- Build with your own DerivedData path:
  `xcodebuild -project RoutineV3.xcodeproj -scheme RoutineV3 -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath build/dd-<you> build`
- Don't use the Simulator control tool or the "iPhone 18 Pro" simulator (the lead uses it for QA).
- Finish with a clean build (no errors, no new warnings in your files).
