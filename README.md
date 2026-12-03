# WorkLedger

[Русская версия](README.ru.md)

WorkLedger is a native macOS menu bar time tracker for client projects and side work. Start a timer in one click, review your hours, and see how much time is left under a contract. Your data stays on your Mac.

## Install on macOS

WorkLedger requires **macOS 14 or later**. The [GitHub release](https://github.com/frostleee/work-ledger/releases/tag/v1.0.0) provides a universal installer for Apple silicon and Intel Macs. You don't need Xcode to install or run it. The app is ad hoc signed, not notarized, so macOS may block a downloaded copy.

1. Download and open `WorkLedger-1.0.0.dmg`, or [build a disk image from source](#build-from-source).
2. Drag **WorkLedger** onto **Applications** in the disk image window.
3. Launch **WorkLedger** from Applications and eject the disk image in Finder.

To update, choose **Quit** from the WorkLedger menu, repeat the installation, and replace the old app. Your journal and settings are stored separately and stay in place.

## Screenshots

### Menu bar timer

<img src="docs/screenshots/menu.png" alt="Menu bar timer" width="336">

### Project journal

<img src="docs/screenshots/journal.png" alt="Project journal" width="760">

### Work calendar

<img src="docs/screenshots/calendar.png" alt="Work calendar" width="720">

## Track your first session

1. Open WorkLedger in the menu bar and choose **Journal and Projects → New Project**. Set an hourly rate or a fixed monthly fee. For example, enter a **€2,700 monthly fee**, a **3-hour daily limit**, a **60-hour monthly limit**, and a **€55/hour overage rate**.
2. Select a project to start its timer. Selecting another project stops the current session and starts the next at the same time. Only one timer can run at a time; choose **Stop** to end it.
3. Open the **Journal** to add time manually, edit session times and notes, or mark a session as non-billable. Sessions cannot overlap, even across projects.

Measurements use the session's start and end times. The active timer is restored when you relaunch the app.

### Overtime and automatic pause

In builds from the current source, WorkLedger can send a macOS notification when a running timer reaches the project's daily or monthly limit. The timer keeps running. Project totals include subprojects, and monthly limits for fixed-fee projects use billable time.

In **Settings → Timer and Notifications**, choose **Pause after inactivity** to enable automatic pause. It is off by default. When WorkLedger detects inactivity beyond the selected period, it saves the session up to the last input, not through the idle period. Start the project again when you return. Allow WorkLedger notifications in macOS System Settings to see the alerts.

The fixed monthly fee is the amount agreed in the contract, not recorded income or a payment. Overage is shown separately as an estimate pending approval. WorkLedger does not convert or combine different currencies.

### Projects and subprojects

Create one level of subprojects, such as **Client → Backend** and **Client → Support**. You can track time on either a parent project or a subproject. The parent total includes its own time and all its subprojects' time; a subproject shows only its own hours.

Deleting a subproject also deletes its entries. Deleting a parent project deletes all of its subprojects and their entries. Stop any active timer on the affected projects before deleting them.

### Work calendar

Select **Calendar** from the menu bar. Dates with work records show the total time for that day. Select a date to view its sessions and filter the calendar by all projects, a parent project and its subprojects, or one subproject.

Sessions that cross midnight are split between days, and the calendar includes elapsed time from a running timer. WorkLedger reads its local journal and does not request access to the macOS Calendar app.

### Language and shortcut

English is the default. Choose **Settings → Language → Русский** to switch to Russian. The change applies immediately and is remembered across launches; it does not translate project names or notes.

Press **⌃⌥⌘W** (Control–Option–Command–W) to open the menu while WorkLedger is running. In **Settings**, you can turn the shortcut on or off and choose whether to show the active project and elapsed time in the menu bar.

## Local data and backups

Projects, sessions, and the active timer are saved to `~/Library/Application Support/WorkLedger/ledger.json`. To back up the journal, quit WorkLedger and copy that file. No account or internet connection is required. WorkLedger does not sync data, take screenshots, or track activity in other apps.

## Build from source

On a Mac with a Swift toolchain from Xcode or the Command Line Tools, run this from the repository root:

```sh
./scripts/build-dmg.sh
```

The [DMG script](scripts/build-dmg.sh) builds for the current Mac architecture by default and verifies the disk image at `dist/WorkLedger-<version>.dmg`. This is a local build: the app is ad hoc signed, not Developer ID signed or notarized.

To reproduce the universal build, use `./scripts/build-dmg.sh --arch arm64 --arch x86_64`.

To build and run without installing:

```sh
./scripts/build-app.sh
open dist/WorkLedger.app
```

### Run the tests

```sh
swift test
```

The tests cover timer switching and recovery, overlapping sessions, date boundaries, billable time, existing journal files, project hierarchy and deletion, and localization catalogs.

### Edit the translations

The installer includes both [English](Sources/WorkLedgerCore/Resources/en.lproj/Localizable.strings) and [Russian](Sources/WorkLedgerCore/Resources/ru.lproj/Localizable.strings) strings. When editing translations, keep the same keys in both files and preserve each positional placeholder's index and type (for example, `%1$@` for text or `%2$ld` for an integer).

## License

WorkLedger is released under the [MIT License](LICENSE).
