# Avedo

English | [Русский](README.ru.md)

A native macOS app that brings your work into one window: daily tasks and plans, projects with participants, companies and contacts, notes, mail, calendar, reminders, semantic search, customizable analytics (reports, charts, and dashboards), Finder artifacts, and a local MCP API for agents. The app is local: data lives in files on this Mac, with no proprietary cloud or external database.

Current version — **0.6.7** (macOS 13 Ventura or later, Apple Silicon). See [CHANGELOG.md](CHANGELOG.md) for the history and [Releases](https://github.com/AndreyVGo/avedo/releases) for the ready-made installer.

## Features

- **Today** — a daily overview: upcoming items, mail, and events on one screen; Avedo opens here on launch while mail is prefetched in the background, so the first screen appears immediately.
- **Tasks** — matrix, tree, and board views in that order show the same list of task cards: the tree is built from each task's parent (`parent:`), subtasks are created in the tree, and deleting a task leaves its subtasks at the root. Cards show the project, assignee, description, links to mail, notes, and artifacts, and a quadrant badge; search works across all three views, closed tasks can be revealed from the filter menu, and change history with undo is supported.
- **Triage** — new tasks arriving from the "Avedo" list in Reminders wait in a queue of open tasks with search and cards showing the project, assignee, links, status, and quadrant. The status circle closes or reopens a task; the `⋯` menu and context menu offer a Status submenu and "Leave unlinked", which keeps the task at the root without a parent and removes it from the queue. Closed tasks do not appear in the queue; an empty queue shows just a short message.
- **Projects** — a hierarchy of projects (contracts), amendments, appendices, epics, and work items; projects and their nodes have an artifacts section. A project has participants with roles; a contact's company is added automatically, deletion can be undone, and the projects list shows a "Participants" column.
- **Companies** — a directory of customers, contractors, and vendors linked to contacts and projects; search for and create a company directly while selecting one.
- **Contacts** — people sync with the Contacts app: name, email, phone, and the "Organization" field; the organization finds or creates a company in the directory, and a company selected in Avedo is written to the contact. Types: Personal, Employee, Contractor, Vendor, Customer, Other. Deleting a person deletes the linked contact. If the Apple Contacts address book is empty while the mapping is not, sync stops with an error and does not recreate contacts en masse. Company, contact, and project directories are returned in pages with search and load-more.
- **Statistics** — a list of saved reports and a table based on the report's columns: data source, "field / operator / value" conditions with AND/OR, column selection and order, and sorting by clicking a header. Reports can be created, edited, duplicated, and deleted; they are stored in `analytics.json` and restored after a restart. Below the table are the report's charts: KPI, bars, columns, line, pie, funnel, and table, grouped only by report columns, with a value (count, unique, sum, average, minimum, maximum, share), sorting, and a top-N limit. A chart stores no data: it updates with the report, and a deleted report or field shows "No report." or "No field.". Dashboards mode builds multiple dashboards from widgets: a widget is a report table or chart, half or full width, with a height from small to large and an order in the grid. Dashboards can be created, renamed, duplicated, and deleted; Edit enables sizes, order, and widget actions. A widget stores no data and updates with its report or chart. Sources include tasks, projects, companies, people, artifacts, loaded calendar days, a reminders snapshot, and local mail and notes indexes; reminders expose a due date, mail exposes a read/flagged snapshot and attachment count, and unknown values stay empty.
- **Calendar** — calendars and events from the system Calendar app via EventKit: a week strip with event dots, a chronological day agenda with an all-day row, compact event cards with calendar colors and a calm empty state; an event opens for editing, and deletion is available from the menu and context menu with confirmation. Separate states for "no access", "no calendars", and an error with a reason, saving the last shown day, a summary, and test buttons in Settings.
- **Mail** — three panes for mailboxes, a dense message list, and a reader backed by the system Mail app: launches Mail.app in the background, gives exact error reasons instead of a generic "not connected", and preserves shown messages on failure. List rows show sender and date on one line, the subject with flags, task links, and thread count, and a one-line snippet; search and the filter menu sit above the list, while indexing and all-mailbox search live in the separate `⋯` menu. The reader shows the subject, sender, compact actions, linked tasks, body, and attachments. Composes outgoing mail and links threads to tasks; Settings → Integrations shows status, summary, and a local indexing toggle.
- **Notes** — notes from the system Notes app: reads all folders, edits, folders, attachments (shows a count and a list of names), and searches the local index. The "Avedo" folder is created when creating a note; Settings → Integrations has a short guide and an "Open Notes" button. A note can be opened in Notes, copied as plain text, or duplicated as a text note; protected notes with attachments or formatting stay read-only.
- **MCP** — a local API for agents: Settings → Integrations has the MCP switch (off by default) and two ready connection options — the modern helper for macOS 15+ and the compatible helper for macOS 13+, each with its own JSON configuration to copy. The server uses a Unix socket with owner-only permissions and an authorization file and exposes read tools for tasks, projects, companies, people, decisions, and search; a separate "Allow task changes" switch adds task creation and updates with validation and a single undo step.
- **Store backup** — the Data section in Settings → Integrations exports and restores the Store as a checked archive with a manifest: unsafe paths, symlinks, and service files are rejected, a safety copy is made before restoring, and failures roll back.
- **Settings** — organized into General, Integrations, Search & AI, Sections, Notifications, Data, and About; integrations use compact rows with clear statuses and one secondary "Check" action, while the backup, embeddings, and agent commands live in their own categories.
- **Semantic search** — an index of notes, mail, and tasks: hybrid search and navigation to a found task, note, or message. The index is built by a button and then updated in the background as changes occur.
- **Reminders** — tasks sync with the "Avedo" list in the Reminders app and show changes from it; new reminders arrive in Triage. When creating the list, Avedo chooses iCloud if it contains reminders, otherwise the local source; Settings → Integrations shows the "Avedo" list and a warning that the local list will not reach the phone.
- **Finder artifacts** — links to files and folders in the task window and on projects: search by name via Spotlight, and if the index has not updated yet, a fallback name search in Documents, Downloads, and Desktop; choosing in Finder, "Take from Finder" (an empty selection or missing window is explained in a message, and Finder is not launched), dragging from Finder, opening, revealing in Finder, and "Locate again" for a missing file. Files themselves are not copied into the app or read for indexing.
- **Interface language** — Russian and English, with a switch in Settings.
- **Automatic updates** — Sparkle quietly checks the feed every 24 hours and downloads the new version itself. With automatic updates on, a ready version is installed when quitting Avedo — with no windows, header button, or mid-work restart; the next launch shows the "What's New" window once. With automatic updates off, checking and installation are manual only, via buttons.

The window uses only system styling: SwiftUI and AppKit components, with the macOS theme. Sections open from the sidebar and the Section menu, and the window has keyboard shortcuts.

## Requirements

- macOS 13 Ventura or later.
- Command Line Tools (`xcode-select --install`) — Xcode is not required: the app builds with `swift build`, and `@State` is replaced by the compatible `AvedoState` wrapper to avoid depending on SwiftUI macros from Xcode.
- Swift 5.9 / SwiftPM (included in Command Line Tools on Ventura and later).
- For MCP, both helpers ship in the bundle: the modern helper requires macOS 15+, while the compatible helper runs on macOS 13+.
- Running tests (`swift test`) requires Xcode 16+ because of Swift Testing; building and running the app does not require Xcode. Packaging App Intents metadata for Shortcuts/Siri (`package-avedo.sh` and release builds) uses Xcode's `appintentsmetadataprocessor`: without Xcode a development build still runs and warns, while release builds require Xcode; the Shortcuts/Siri intent is unavailable in builds without metadata.

## Build and install

### Ready-made image

Download `Avedo-0.6.7-macOS-arm64.dmg` from Releases, open it, and drag `Avedo.app` onto the Applications shortcut.
On first launch, because the signature is not a Developer ID, macOS will ask for confirmation: right-click `Avedo.app` in Applications → Open.
Apple Silicon only (M1 and later), arm64.

### From source

From the repository root:

```sh
# Build the Avedo.app bundle in app/.build/Avedo.app (ad-hoc signature)
app/scripts/package-avedo.sh

# Build a DMG with an Applications shortcut in ../avedo-release
app/scripts/package-dmg.sh

# Build a release: bundle, ZIP, DMG, SHA256SUMS, and appcast.xml
AVEDO_SIGN_IDENTITY="Avedo Local Signer" AVEDO_RELEASE=1 app/scripts/release-avedo.sh

# Build and install into /Applications, record the store path
app/scripts/install-avedo.sh

# Build and open the window (without installing)
app/scripts/open-avedo.sh
```

Script environment variables:

- `AVEDO_INSTALL_DIR` — where to install `Avedo.app` (default `/Applications`).
- `AVEDO_STORE_DIR` — data directory for installing and opening (default `~/Library/Application Support/Avedo/Store`). When set, installation does not overwrite the `store-path` pointer.
- `AVEDO_SIGN_IDENTITY` and `AVEDO_SIGN_KEYCHAIN` — a custom signing certificate and keychain. Without them, the bundle is signed ad-hoc.
- `AVEDO_RELEASE=1` — release build: without `AVEDO_SIGN_IDENTITY`, the script stops; an ad-hoc signature is not allowed.
- `AVEDO_VERSION` and `AVEDO_BUILD` — version and build number for test builds only; `Info.plist`, `CHANGELOG.md`, and README versions change at release time.
- `AVEDO_RELEASE_DIR`, `AVEDO_VERSION`, `AVEDO_ARCH` — directory and version/architecture name for `package-dmg.sh` (default `~/Projects/30-Tooling/avedo-release`, version from `Info.plist`, `arm64`).
- `AVEDO_SKIP_PACKAGE=1` — do not rebuild the bundle in `package-dmg.sh` if it is already built (this is what `release-avedo.sh` does).

`install-avedo.sh` does not open the window itself. A ready bundle can be launched from Applications; no build is performed in that case.

### Release signing

The bundle built by `package-avedo.sh` is signed ad-hoc, and that is only suitable for development: an ad-hoc signature relies on the cdhash, and the cdhash changes on every build, so macOS treats the updated app as new and resets granted permissions.

A release needs one long-lived certificate in the keychain: it produces the same designated requirement (DR) across all builds, and permissions survive updates. Currently this is a custom certificate; later it should be a Developer ID.

```sh
# release build: without a signature, the script stops
AVEDO_RELEASE=1 AVEDO_SIGN_IDENTITY="Avedo Release" app/scripts/package-avedo.sh

# verify the signature and DR of the new bundle
app/scripts/check-avedo-requirement.sh app/.build/Avedo.app

# compare the DR with the already installed app
app/scripts/check-avedo-requirement.sh --expect /Applications/Avedo.app app/.build/Avedo.app
```

`package-avedo.sh` prints each build's DR as a `DR: ...` line. The installer updates the app only when the new bundle's DR matches the installed one; an ad-hoc signature and a cdhash-based DR are treated as an error by the check.

### Sparkle automatic updates

Avedo updates via Sparkle 2.11. `Sparkle.framework` is embedded in the bundle at build time; checking uses `SUFeedURL` = `https://github.com/AndreyVGo/avedo/releases/latest/download/appcast.xml`, and the update archive is signed with the EdDSA key from `SUPublicEDKey` in `Info.plist`.

- Checking runs every 24 hours on launch and on returning to the window, and also via **Avedo → Check for Updates…**.
- The "Automatic Updates" toggle is on by default. With it, Sparkle quietly checks the feed, downloads the archive itself, and prepares the installation; a ready version is installed when quitting Avedo by Sparkle's standard installer, with no modal windows, header button, or mid-work restart. Settings → About Avedo shows a calm status: "Update X is ready · will install on quit".
- With automatic updates off, no background check runs: you check manually and install with the "Update" button in the header or "Update and Relaunch" in Settings. In manual mode, Avedo downloads the archive itself and keeps it in `~/Library/Application Support/Avedo/updates` between launches; when the install button is pressed, Sparkle receives it through a short-lived local feed, verifies the EdDSA signature, and installs it without downloading from the network again.
- After the first launch of a new build, the "What's New" window is shown once with the appcast notes in the interface language. Notes are saved before installation to `~/Library/Application Support/Avedo/updates/pending-release-notes.json` together with the build number, and the "version/build" mark is saved in settings. While a different build is running (including after quitting before installation), the window does not open, and the installed build removes its archive and notes from `updates/` at launch.
- Checking is disabled for `--render-dir` and with `AVEDO_UPDATE_DISABLED=1`.

The EdDSA private key lives outside the repository at `~/Library/Application Support/Avedo/signing/sparkle-eddsa.key` with permissions 0600; the public key is written to `Info.plist`. Losing the private key means an already installed copy cannot be updated, so keep it backed up separately and never put it in git.

A release is built by one script:

```sh
AVEDO_SIGN_IDENTITY="Avedo Local Signer" AVEDO_RELEASE=1 app/scripts/release-avedo.sh
```

The script builds the bundle with a permanent signature and places `Avedo-0.6.7-macOS-arm64.zip` (`ditto -c -k --sequesterRsrc --keepParent`), `Avedo-0.6.7-macOS-arm64.dmg`, `SHA256SUMS`, and an EdDSA-signed `appcast.xml` in `../avedo-release`. Release notes come from `app/Support/ReleaseNotes/<version>.md` with `### English` and `### Русский` sections. The ZIP, DMG, and `appcast.xml` are uploaded to a GitHub Release tagged `v0.6.7` (the feed looks for `appcast.xml` in the latest release).

Release variables: `AVEDO_SPARKLE_KEY_FILE` — the EdDSA key file, `AVEDO_RELEASE_NOTES` — the notes file, `AVEDO_RELEASE_DIR` — the release directory, `AVEDO_SIGN_KEYCHAIN` — the certificate keychain, `AVEDO_ARCH` — the architecture in file names.

Limitations: the release is signed with the custom `Avedo Local Signer` certificate and `spctl` rejects it — distribution requires a Developer ID and notarization; the certificate has no team ID, so Sparkle does not verify XPC connections by team ID; installing into `/Applications` on macOS 13+ may ask for an "App Management" confirmation. Turning the toggle off after Sparkle has already prepared an install-on-quit does not cancel that installation: there is no public API to cancel it, and the toggle affects subsequent checks.

Manual build (Xcode is not required; Command Line Tools are enough):

```sh
cd app
swift build
```

## Where data is stored

By default, the app reads and writes the directory:

```
~/Library/Application Support/Avedo/Store
```

Inside are plain files:

- `settings.json` — section, task layout, expanded nodes, and settings;
- `analytics.json` — saved reports, their charts and dashboards, the selected report and dashboard;
- `tree.json` — the legacy node tree: read once to migrate into tasks and never written again;
- `people.json`, `companies.json`, `contracts.json` — directories and contracts;
- `tasks/*.md` — tasks in Markdown with a header;
- `decisions/*.md` — decisions and answers; a decision's group is always `manage`, while the legacy `money` group from earlier versions is read as `manage` and rewritten on save.

`analytics.json` is written atomically with 0600 permissions. A corrupt or missing file is read as an empty configuration: the section opens with an empty list, and the file is created on the first save of a report, chart, or dashboard. Unknown keys in the file, report, chart, dashboard, and widget, reports from unknown sources, charts of deleted reports, and widgets of deleted reports or charts are preserved without loss. Charts and dashboards are not part of the task undo history and do not write `settings.json`.

The task tree lives in the tasks themselves: a card's file header has an optional `parent: <id>` field, and a task without it is a root. A new task from Reminders is marked in its file header with `needsTriage: true` before triage; the field is written only on marking, and cards without it are read as triaged. On the first launch with a legacy `tree.json`, its nodes are migrated once into tasks preserving nesting, titles, and status; a migration flag is written to `settings.json`, and `tree.json` itself stays unchanged on disk. Subsequent launches do not create duplicates.

The legacy `rates.json`, if left from earlier versions, is no longer read or written; the app does not touch it.

The path can be set explicitly with the launch argument `--store <directory>` or the `AVEDO_STORE_DIR` environment variable for scripts. An installed copy takes the path from `~/Library/Application Support/Avedo/store-path` if it is written. On first launch without an existing store, the app creates the directory and a minimal empty desk without overwriting existing files. If there is no `settings.json` at the path, an explicit `--store` gets an empty desk; corrupt files are not repaired automatically — the app reports that files could not be read.

Local indexes and service files (mail index, notes index, artifact map, reminders and contacts mapping) live alongside, in `~/Library/Application Support/Avedo`, outside the data directory and the repository.

## Apple services and permissions

The app uses system apps and requests access only on the first visit to the relevant section:

- **Calendar** — access to calendars and events (EventKit).
- **Reminders** — full access to reminders to sync the "Avedo" list (EventKit).
- **Contacts** — access to the address book to sync people with the Contacts app (Contacts).
- **Automation** — control of Mail, Notes, and Finder via Apple Events/JXA: reading mail and notes, composing outgoing mail, taking files from Finder.
- **Documents, Downloads, and Desktop folders** — access to files you select for artifacts.
- **Spotlight** — finding files by name for artifacts: Spotlight metadata first, and when the result is empty, a name walk in Documents, Downloads, and Desktop without reading file contents.

Permissions are granted in System Settings → Privacy & Security. Denying access does not break other sections: the service simply remains unavailable.

## Privacy

- All data is stored locally on your Mac in JSON and Markdown files; the app has no proprietary cloud, server, or database.
- Mail, notes, calendar events, and reminders stay in the system apps; the app reads them with permission and stores only local indexes in `Application Support/Avedo`.
- Keys, tokens, passwords, mail, and personal data must not enter the repository. Data directories, artifacts, prototypes, and internal notes are excluded from git via `.gitignore`.
- Artifact contents are not copied into the app or sent anywhere; task files store only a link identifier and title.
- The app collects no telemetry and sends no data to external services. The only network access is checking for updates and downloading a new version from GitHub Releases via `SUFeedURL`; automatic updates can be disabled in Settings, and test launches (`--render-dir`, `AVEDO_UPDATE_DISABLED`) do not perform it.

## Tests

Tests use Swift Testing, so running them requires Xcode 16+ (Xcode is not required to build and run the app):

```sh
cd app
swift test
```

A single suite or filter:

```sh
cd app
swift test --filter AvedoDataTests
```

Test coverage by layer (runs tests with `--enable-code-coverage` and prints a table):

```sh
app/scripts/coverage-avedo.sh
app/scripts/coverage-avedo.sh --output artifacts/coverage.md
app/scripts/coverage-avedo.sh --no-run   # recalculate from the last run
```

## OpenSpec

Behavior changes are described through OpenSpec: specifications live in `openspec/specs`, active proposals in `openspec/changes`, and project rules in `openspec/config.yaml`.

```sh
openspec validate --all
```

The archive of completed changes is stored locally and is not part of the repository.
