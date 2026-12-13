# Grow X: my day, scored

A native iPhone app that turns your whole day into a game. Every day gets a score out of 100, your Top 3 decide what matters, a desk-clock focus timer keeps you on task, and levels, streaks and a weekly boss keep you coming back.

I built it for myself with [Claude Code](https://claude.com/claude-code) and use it every day. This repository is the public copy of the code, with **sample data** in place of my real numbers.

![Grow X screens](docs/screenshots/overview.jpg)

**Want to try the idea without an iPhone build?** The web version, [Daily Routine](https://github.com/ajayramxai/daily-routine), runs in any browser: **[▶ Try it live](https://ajayramxai.github.io/daily-routine/)**.

## What it does

| | |
|---|---|
| **Today** | One score out of 100, your Top 3, what you should be doing right now, and a day plan that pings you as each block starts. |
| **Focus mode** | A full-screen timer you can turn sideways like a desk clock. It also runs in the Dynamic Island and on the Lock Screen. |
| **Journey** | Every day on a path, coloured by how it went, plus a 16-week consistency heatmap. |
| **Stats** | Hours per day, value created, sleep and screen time. Tap any bar for the whole day. |
| **Goals** | Money, followers and fitness goals, tracked daily. |
| **Game layer** | XP, levels, streaks, trophies and a weekly boss to beat. |
| **Widgets** | Now, Top 3, Score and Consistency widgets for the Home Screen. |
| **Private by design** | Face ID lock. Data lives only on the phone, with a weekly backup to the iCloud Drive folder you pick. No server, no account. |

### How a day is scored

| Part | Points |
|---|---|
| Top 3 priorities | 25 (P1 12.5, P2 7.5, P3 5) |
| Work: 6 hours or 4 videos, whichever is higher | 25 |
| Value created | 15 |
| Outreach | 10 |
| Personal brand | 10 |
| Workout | 10 |
| Learning, building and reading | 5 |
| Going over your screen-time limit | −5 |

80+ is hyper productive, 60+ productive, 40+ average, 20+ non-productive, and below that a wasted day. The streak counts productive days.

## Screens

<p>
<img src="docs/screenshots/01-today.jpg" width="200" alt="Today">
<img src="docs/screenshots/02-focus.jpg" width="200" alt="Focus mode">
<img src="docs/screenshots/03-journey.jpg" width="200" alt="Journey">
<img src="docs/screenshots/04-plan.jpg" width="200" alt="Day plan">
<img src="docs/screenshots/05-stats.jpg" width="200" alt="Stats">
<img src="docs/screenshots/06-goals.jpg" width="200" alt="Goals">
</p>

All numbers in the screenshots are sample data.

## Built with

- SwiftUI, iOS 17+, Swift Charts
- WidgetKit widgets and an ActivityKit Live Activity for the focus timer
- HealthKit (sleep and workouts), Face ID, local notifications
- A single JSON file for storage, with backup and restore
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) for the project file

## Run it yourself

You need a Mac with Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

1. Clone the repo and open the folder.
2. In `project.yml`, set `DEVELOPMENT_TEAM` to your Apple team ID, and change `com.achievercoach` in the bundle IDs and app group to your own prefix (a free Apple ID works).
3. Run `xcodegen generate`, open `RoutineV3.xcodeproj` and run the `RoutineV3` scheme on a Simulator or your iPhone.

The first launch loads the sample data from `RoutineV3/Resources/seed-v2.json`. Edit `RoutineV3/Views/Play/WeekPlan.swift` to set your own weekly schedule.

## Why I built it

I kept making routines and dropping them after a few days. Scoring the day, with a streak to protect and a boss to beat, is what finally made it stick. It started as a web app ([Daily Routine](https://github.com/ajayramxai/daily-routine)) and grew into this native iPhone app.

Built by [Ajay Ram](https://github.com/ajayramxai) · [Instagram](https://instagram.com/ajayram.xai) · [YouTube](https://www.youtube.com/@AjayRamXAI)

## License

Code: MIT. The Anton font is under the SIL Open Font License (see `licenses/`).
