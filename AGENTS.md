# AGENTS.md

Avedo is a local-first, native macOS work desk written in SwiftUI and AppKit. It keeps daily tasks and plans, projects and contracts, companies and contacts, notes, mail, calendar, reminders, semantic search, and Finder artifacts in one window. User data stays in local files on the Mac.

This file is for coding agents working on this repository. Read it before changing code, data, UI, or behavior.

## Product and usage

Avedo is a desktop app for a single user on macOS 13 Ventura or later (Apple Silicon, arm64). Main sections live in the sidebar and in the “Section” menu:

**Product first.** Avedo is a product for future users, not a private setup for the owner. Do not propose or ship solutions that depend on the owner's machine, personal paths (for example `~/.local/bin/wk`), private Apple frameworks, Full Disk Access, a macOS release newer than the deployment target, or manual per-user permissions. Every capability must work for any user on supported macOS 13+ through the official APIs and permissions already documented in this file; when a capability would require relaxing those boundaries, treat it as a product risk and keep the safe general fallback.

- **Today** — a daily summary of upcoming tasks, mail, and calendar events.
- **Tasks** — board, matrix, and tree (“Depo”) over one list of task cards with branches, comments, links to mail/notes/artifacts, closed tasks, and undoable history. The tree is built from `WorkCard.parentID` (file field `parent:`); subtasks are created in the tree, a deleted task leaves its children at the root, cycles are refused. The legacy `tree.json` (`TreeNode`) is read once, migrated into cards on first launch, and then left on disk untouched.
- **Triage** — cards created by new reminders in the “Avedo” list carry `needsTriage` (file field `needsTriage: true`, written only when set); the sidebar section shows them with a badge and offers “Сделать подзадачей” (pick a parent, cycles refused) and “В корень”, which clear the mark and leave the list. Both changes are one undo step. Cards created in Avedo and older cards without the field are never triaged. An empty section says “Новых задач нет” and that reminders from the Avedo list appear there.
- **Projects** — a hierarchy of projects (contracts), supplementary agreements, appendices, epics, and work items; artifacts and project participants with roles.
- **Companies / Contacts** — local directories linked to projects and Apple Contacts; contacts sync through the Apple “Contacts” app.
- **Statistics** — saved reports: a list, a report table with click sorting, and a report editor (source, conditions, columns, sorting); below the table, charts of that report (KPI, bars, columns, line, pie, funnel, table) with grouping by report columns only, measure, sort, and top-N limit. Charts are views over reports: they store no data, recompute from the current report, and degrade to “Нет отчёта.” / “Нет поля.” / “Нет данных.”. The “Отчёты / Дашборды” picker switches to dashboards: several named `LazyVGrid` canvases of widgets, each widget a report table or a chart with half/full span, small/medium/large height, and order in the grid. Widgets also store no data and degrade the same way; “Править” enables resize, reorder, and widget actions. Reports, charts, dashboards, and the selected report/dashboard live in `analytics.json`. Facts come only from already loaded local state: cards and directories, loaded calendar days, the reminders snapshot (including the read-only due date), the mail index (including the read/flagged/attachment snapshot), and the notes index; unknown values stay empty.
- **Calendar / Mail / Notes / Reminders** — system integrations with Calendar, Mail, Notes, and Reminders; Mail runs in the background without showing a window, and Calendar uses EventKit directly. A new “Avedo” list is created in an iCloud source that already has reminders, otherwise in the local source; the list's `listIsLocal` flag is stored in `reminders-map.json` and Settings → Integrations warns that a local list will not reach the phone. The same Settings block lists the “Avedo” reminders list, states that tasks from the Avedo list on the phone appear in Triage, says Notes are read from all folders and that the Avedo folder is created with a note, and offers “Открыть Напоминания” and “Открыть Заметки”.
- **Auto-update** — Sparkle 2.11 with the production appcast at `https://github.com/AndreyVGo/avedo/releases/latest/download/appcast.xml`. A check runs every 24 hours on launch/activation and on demand. With Automatic Updates on (the default), Sparkle checks silently, downloads the archive and prepares the install in the background; the ready version is installed by Sparkle's standard installer when Avedo quits — no modal window, no **Обновить** button in the header, no relaunch mid-work, and the next launch starts the new build. Settings → About Avedo then shows the calm status **Обновление X готово · установится при выходе**. With Automatic Updates off, background checks stop and the owner works manually: **Проверить обновления**, then **Обновить** in the header or **Обновить и перезапустить** in Settings. The header control is shown only in manual mode while an update is available or busy (progress and cancel); Settings → About Avedo always shows the version, status, **Проверить обновления** and the Automatic Updates toggle; the Avedo menu has **Проверить обновления…**. In manual mode Avedo downloads the archive itself and keeps it between launches in `~/Library/Application Support/Avedo/updates`; only when the owner presses install does a short-lived loopback feed hand that same signed archive to Sparkle, so quitting before the button never installs silently. Release notes from the appcast are saved before installation with the update's short version and build number and shown exactly once after that same build really starts, in a **Что изменилось** window in the interface language (`### English` / `### Русский` sections); while an older build is running they stay on disk unshown and unmarked, and the installed build clears its cached archive and notes from `updates/` on launch. Turning Automatic Updates off after Sparkle has already prepared an install-on-quit does not cancel that install (Sparkle has no public cancel), and the toggle governs later checks. Updates are disabled for `--render-dir` and `AVEDO_UPDATE_DISABLED`.
- **Semantic search** — a hybrid index of notes, mail, and tasks. The index is built on user action and then refreshed in the background after initial setup.
- **Artifacts** — references to files and folders in Finder, stored by reference. Name search uses Spotlight first and falls back to a bounded name-only walk of `~/Documents`, `~/Downloads`, and `~/Desktop` when Spotlight returns nothing; the Finder selection treats an empty selection, a missing window, and `-1728` as an empty result, and does not launch Finder when it is not running.

On first launch Avedo creates the default local store at `~/Library/Application Support/Avedo/Store`; direct development runs can override it with `--store`, and the scripts accept `AVEDO_STORE_DIR`. The app requests Calendar, Reminders, Contacts, Automation, and folder access only when a section needs it. Mail and Calendar show a concrete reason and a button to open the relevant System Settings page when access is denied. The interface language is Russian or English (Settings).

## Commands

Run from the repository root unless noted.

| Task | Command |
| --- | --- |
| Build the app target | `app/scripts/package-avedo.sh` |
| Build and install into `/Applications` | `app/scripts/install-avedo.sh` |
| Build and open without installing | `app/scripts/open-avedo.sh` |
| Build a DMG in `../avedo-release` | `app/scripts/package-dmg.sh` |
| Build a release (app, ZIP, DMG, SHA256SUMS, appcast) | `AVEDO_SIGN_IDENTITY="Avedo Local Signer" AVEDO_RELEASE=1 app/scripts/release-avedo.sh` |
| Build only | `swift build --package-path app` |
| Run all tests | `swift test --package-path app` |
| Run one test target | `swift test --package-path app --filter CalendarTests` |
| Validate OpenSpec | `openspec validate --all` |
| Validate one change | `openspec validate <change-id> --strict --no-interactive` |

Tests use Swift Testing and require Xcode 16+; building and running the app only requires Command Line Tools. If Xcode is installed but not selected, prefix test commands with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. CI in `.github/workflows/avedo.yml` runs tests, packages the app, checks that the bundle contains no `data/` directory, verifies a macOS 13.0 minimum, and builds a DMG.

`app/scripts/package-avedo.sh` produces `app/.build/Avedo.app` with an ad-hoc signature by default. `AVEDO_SIGN_IDENTITY` and `AVEDO_SIGN_KEYCHAIN` select a real signing identity; ad-hoc signing can reset TCC permissions after reinstall. Release scripts read the version from `app/Support/Info.plist` and write the DMG to `AVEDO_RELEASE_DIR`. `release-avedo.sh` requires `AVEDO_RELEASE=1` (sets it itself) and an EdDSA key file outside the repository.

## Repository layout

- `app/Sources/AvedoCore/` — domain models, `AvedoModel` state and actions, feature extensions (`AvedoModel+*.swift`), embedding index, validation, update models (`UpdateNotes.swift`, `UpdatePhase.swift`, `UpdateAvailability.swift`, `UpdatePreferences.swift`, `UpdatePackage.swift`), and other testable logic. Analytics lives in `AvedoCore/Analytics/`: catalog, engine, report and chart drafts, dashboard and widget models; chart drawing stays in `app/Sources/Avedo/AnalyticsChartView.swift`, widget cards in `app/Sources/Avedo/AnalyticsWidgetCard.swift`.
- `app/Sources/AvedoData/` — file-backed storage (`FileAvedoStore`, `UpdateNotesStore`, `UpdatePackageStore`), JSON/Markdown persistence, and data validation. This is the only layer that reads or writes the store directory.
- `app/Sources/Avedo/` — SwiftUI/AppKit views, app entry point, Apple integration stores (EventKit calendar/reminders, Contacts, Mail/Notes/Finder JXA), update controller, Sparkle user driver, app-owned downloader and install-time loopback feed (`AvedoUpdates.swift`, `AvedoUpdateUserDriver.swift`, `UpdateDownloader.swift`, `UpdateFileServer.swift`, `UpdateViews.swift`), localization helpers, and packaging support.
- `app/Support/Localization/{ru,en}.lproj/Localizable.strings` — user-facing strings in both languages.
- `app/Tests/AvedoCoreTests`, `AvedoDataTests`, `AvedoTests` — Swift Testing suites using fakes and temporary directories.
- `openspec/specs/` — current behavior specifications; `openspec/changes/` — active change proposals. `openspec/changes/archive/` is local and ignored by git.
- `app/scripts/` — packaging, installation, and launch scripts.

Do not rely on a clean `.build` directory; SwiftPM incremental state can become stale. If a Swift Testing macro fails with “plugin for module 'TestingMacros' not found”, run `swift package clean --package-path app` and rebuild.

## Data and privacy boundaries

- Default store: `~/Library/Application Support/Avedo/Store`; override with `--store <path>` or `AVEDO_STORE_DIR`. Important files: `people.json`, `companies.json`, `contracts.json`, `settings.json`, `analytics.json`, `tree.json`, `tasks/*.md`, `decisions/*.md`. Task cards store their parent as the optional `parent:` field and the triage mark as the optional `needsTriage:` field (written only when true, missing means false); `tree.json` is legacy — read for migration only and never rewritten, with the one-time migration marker in `settings.json`. A legacy `rates.json` is neither read nor written; leave it on disk untouched.
- Local caches and service indexes (mail, notes, embeddings, contacts map, artifact map, reminders mapping) live beside the store in `~/Library/Application Support/Avedo`, outside the repository and outside the store directory. Pending release notes for the **Что изменилось** window live in `~/Library/Application Support/Avedo/updates/pending-release-notes.json` (with the target version and build); the downloaded update archive and its EdDSA metadata live beside them in `pending-update.json` and `update-*.zip` (manual update mode only — in automatic mode Sparkle keeps its own download and prepares install-on-quit), and the launch of the installed build removes them.
- The update window state is a pure model: `UpdatePhase` (including `.installOnQuit`) and `UpdatePresentation` decide header and Settings controls for both modes. `applicationShouldTerminate` only flushes the mail index; Sparkle's installer waits for the process to exit, so data is already saved and an unexpected termination does not break the prepared install.
- The Sparkle EdDSA private key is never committed or printed: it lives in `~/Library/Application Support/Avedo/signing/sparkle-eddsa.key` with mode 0600 (or the login keychain). Only `SUPublicEDKey` belongs in `Info.plist`. Losing the private key means installed copies can no longer be updated.
- The UI must not read or write store files directly. All persistence goes through `AvedoModel` and `AvedoData`/`FileAvedoStore`; validate unique IDs and references when changing schemas.
- Never commit user data, `data/`, `artifacts/`, `.env*`, keys, tokens, passwords, mail contents, or private notes. Do not read `.env` or credentials unless the user explicitly asks and the task requires it.
- Keep the app local-first: do not introduce network calls, telemetry, or external storage without explicit user instruction. The only external network access is the update check and archive download from the configured appcast (by Sparkle in automatic mode, by Avedo itself in manual mode); the manual install step also starts a short-lived loopback feed for the already downloaded archive. Updates must stay user-disableable (`AVEDO_UPDATE_DISABLED`, `--render-dir`).
- Mail, Calendar, Reminders, Contacts, Notes, and Finder are accessed only through official Apple APIs: EventKit for Calendar/Reminders, Contacts framework for contacts, Apple Events/JXA for Mail/Notes/Finder. Do not read Mail’s SQLite database or request Full Disk Access.
- Tests must use fakes, temporary directories, and stubbed runners. Do not touch live Notes/EventKit/Mail/Contacts/Finder/store data, do not call `osascript` against user apps, and do not write to the user’s real store.
- Never bypass the contacts safety guard: when the Apple “Contacts” address book is unexpectedly empty while mappings and people exist, sync must stop with an error instead of mass-recreating contacts.

## Engineering conventions

- Prefer native SwiftUI and AppKit controls. Use the system theme and native controls; do not restyle controls or add custom palettes and decorative backgrounds.
- Keep the interface minimal and self-explanatory. Do not add explanatory hint text; make controls and states understandable from the UI itself. New user-facing strings belong in both `ru` and `en` localization files.
- Views stay thin: state and actions in `AvedoModel` (or `AvedoModel+Feature` extensions), persistence in `AvedoData`. Do not put file I/O or JSON parsing into views.
- Preserve existing behavior unless the task changes it. Do not mix unrelated refactors with a feature or bug fix. Keep changes small and reviewable.
- Keep the macOS 13 deployment target and arm64 build. Do not introduce dependencies or Xcode-only features that break `swift build` with Command Line Tools.
- Use the existing error/status pattern for integrations: distinguish denied, not determined, no accounts/calendars, timeout, and failure with a concrete reason; preserve the last good display on failure where implemented. Do not collapse all failures into “not connected”.
- Keep the Statistics section honest: no invented counts, money figures, unread flags, due dates, or attachment counts. A missing value in a local index is “unknown”, not `false` or zero.

## OpenSpec workflow

Behavior, data, and UI changes require an OpenSpec change under `openspec/changes/<change-id>/`:

1. Write `proposal.md`, `design.md`, `tasks.md`, and `specs/<capability>/spec.md`.
2. OpenSpec artifacts are written in Russian; keep structural headings and `SHALL`/`MUST` keywords in English.
3. Each task must include a concrete verification method. Do not edit code outside the change’s tasks.
4. Run `openspec validate <change-id> --strict --no-interactive` and `openspec validate --all`.
5. Archive only after every task is verified; archiving updates `openspec/specs/`. Do not archive while a task (including manual smoke) is open.

The project-specific rules in `openspec/config.yaml` are authoritative for OpenSpec content and the data-layer boundary.

## Git, review, and release rules

- Do not run `git commit`, `git push`, install the app, or launch Avedo unless the user explicitly asks or approves that action. When asked to commit, stage and commit in separate commands; preserve unrelated working-tree changes.
- Commit messages are written in Russian unless the user requests another language. Release notes are published in English and Russian; English first on GitHub.
- `CHANGELOG.md` and release notes are written for people, not agents: a few short bullets on what changed for the user, in plain language, without internal method names, thresholds, tool counts, or implementation details. Keep technical details in README and OpenSpec.
- Before finishing any code change: run the relevant tests, then the full `swift test --package-path app`, and `openspec validate --all` when OpenSpec exists. Report changed files, exact checks, and remaining limitations honestly.
- Versioning is SemVer. Update `CFBundleShortVersionString` and `CFBundleVersion` in `app/Support/Info.plist`, `CHANGELOG.md`, and the README version/DMG name together. Tags use `vX.Y.Z`.
- Release sequence: tests and OpenSpec green → build/install → manual smoke if requested → commit/tag → push and GitHub Release/DMG only with explicit approval. `app/scripts/release-avedo.sh` builds the release-signed app, ZIP, DMG, `SHA256SUMS` and `appcast.xml` with the EdDSA signature; upload ZIP, DMG, `SHA256SUMS` and `appcast.xml` to the `vX.Y.Z` GitHub Release (the feed reads `latest/download/appcast.xml`).
- Never claim a task is done from an agent’s summary alone: verify the artifact by running tests/build or inspecting the changed files and real output. If a command is blocked or a permission is missing, stop and report it instead of working around it.

## Done checklist

- [ ] Behavior change has an OpenSpec change and validation passes.
- [ ] New/updated tests cover the behavior; full test suite is green.
- [ ] User-facing strings exist in Russian and English; no explanatory hints added.
- [ ] UI still uses native SwiftUI/AppKit and the data layer boundary is respected.
- [ ] No secrets, user data, store files, or private content were read or committed.
- [ ] Build/package succeeds; app bundle contains no data; macOS 13.0 minimum is intact.
- [ ] Report lists changed files, executed checks, and known limitations.
