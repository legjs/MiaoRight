# Changelog

All notable changes to MiaoRight are documented in this file.

The format follows [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/), and this project uses [Semantic Versioning](https://semver.org/). 简体中文版见 [CHANGELOG.zh-CN.md](CHANGELOG.zh-CN.md)。

## [0.1.15] - 2026-12-11

### Added

- Cut and paste is back in Finder as a full workflow: press ⌘X (customizable) to cut selected files with a pending badge, right-click the destination folder or a sidebar item and choose Paste Here, paste from the menu bar into favorites or a chosen folder, and cancel or retry pending moves with undo support.
- Cut items are recorded in clipboard history, and failed moves keep the remaining items queued.
- New-file and new-folder dialogs focus the input and preselect the default name; for files only the base name is selected so the extension stays intact.
- Right-click menu items for open-with and terminal apps now show each app's real icon.

### Changed

- The 压缩… menu item opens the compression window directly, and encryption moved into the window as a Password Protection toggle; enabling it hides TAR.GZ and switches the format back to ZIP.
- New TXT/Markdown/RTF/Word/Excel/PPT/Folder actions are grouped in a New submenu that also works when right-clicking a folder.
- Launching MiaoRight again activates the running instance; Finder-triggered actions hand their requests to it instead of starting a duplicate process.

### Fixed

- Copy File Path and Copy File Name write the clipboard natively, fixing empty clipboard results for paths with spaces or non-ASCII characters.
- RAR extraction auto-detects RAR4 and RAR5 archives; extracting RAR4 files no longer fails silently.

## [0.1.14] - 2026-12-01

### Added

- The General page lists bundled open-source components with licenses and links under Open Source Acknowledgements, with the complete notices one click away.
- Third-party license texts now ship as one deduplicated notices document; 7-Zip and Dufs source is offered by reference from the app.

### Changed

- Switching settings pages no longer stalls: terminal detection, network address lookup, and vault state checks run off the main thread, and terminal detection is cached per session.
- The app bundle shrank from 22 MB to 17 MB by merging duplicate license files, compressing icon artwork without visible loss, and dropping duplicate source archives.

### Fixed

- Full Disk Access detection no longer opens protected files during launch, so the system no longer asks to access other apps' data on every start.

## [0.1.13] - 2026-12-01

### Added

- LAN sharing resumes automatically on launch after being started, and the settings tab selection is clearly highlighted in dark mode.

### Fixed

- The automatic permission guide no longer reappears on every launch after the user dismisses it within the same build.
- The Clipboard page folds the Accessibility authorization into the Paste on Select row.
- Development builds pin their designated requirement so TCC grants survive rebuilds.

## [0.1.12] - 2026-12-01

### Fixed

- Finder context-menu icons now render with the active appearance label color; dark mode shows white icons.
- Every context-menu entry uses the appearance-aware renderer, and the permission guide no longer asks to enable an already-running Finder extension.


### Fixed

- Finder context-menu icons now render with the active appearance label color; dark mode shows white icons.


## [0.1.11] - 2026-11-30

### Added

- Added Dufs-based LAN web sharing with Finder actions, user groups, per-item anonymous grants, and independent Read, Upload, Overwrite, and Delete permissions.
- Supported files such as images, PDF, text, audio, and video now open directly in the browser; HTML, scripts, and SVG remain downloads.

### Changed

- Permission status now reads live TCC decisions, explains when Accessibility needs a relaunch, and polls with cached Finder status to avoid repeated helper processes.
- LAN sharing follows the same network interface when its DHCP address changes and resumes after the network returns.

### Fixed

- Finder context-menu icons now use template images so they remain readable in dark mode.

## [0.1.10] - 2026-11-30

### Changed

- Replaced the app, Finder extension, and menu-bar icons with a cat-shaped mouse design emphasizing the right mouse button.
- Added automatic startup checks for the Finder extension, Accessibility, and Full Disk Access, with one permission guide supporting app-icon dragging and live authorization status.
- Settings entry points now open General. Granted system permissions show their status without redundant check buttons.
- Move To → Other Location opens the folder picker directly and uses its Move button for confirmation. Moving directly to a favorite folder still asks for confirmation.

### Fixed

- Restored Copy To, Move To, and Other Location entries. Adding favorite folders preserves access to all enabled destinations and the arbitrary folder picker.
- Explicitly bound Finder menu clicks to their action handler, restoring copy and move execution.
- Prevented system reopen events during a cold launch from unexpectedly opening Settings.
- Kept compression results inside the archive dialog instead of opening a separate results window.

## [0.1.9] - 2026-11-27

### Added

- Added separate standard and encrypted compression dialogs with archive naming, format selection, and a folder picker.
- Added a progress window for longer extractions and an Other Location option to the Copy To and Move To submenus.

### Changed

- Moved compression and Extract Here to the top level of the Finder context menu. Extract Here recognizes supported archive formats and unwraps a single top-level folder.

### Fixed

- Restored the Move To icon and removed duplicate or redundant Finder menu items.

## [0.1.8] - 2026-11-27

### Added

- Added Skip This Version to the update dialog, with a Stop Skipping control in the update preferences and automatic reminders once a newer version ships.
- Update downloads now retry up to three times before reporting a failure.

### Changed

- The download failure message now explains the network cause and points to the DMG on the release page.

## [0.1.7] - 2026-11-27

### Changed

- Moved General to the first tab in the settings navigation.
- Removed the language switcher from the update dialog release notes; notes follow the app language.

### Fixed

- Fixed the settings window opening automatically right after an in-place update relaunch; the app now restarts silently into the menu bar.

## [0.1.6] - 2026-11-27

### Fixed

- Fixed the settings window opening automatically right after an in-place update relaunch; the app now restarts silently into the menu bar.

## [0.1.5] - 2026-11-27

### Added

- The update dialog shows live download progress with a percentage and a progress bar, mirrored in the menu bar item.
- The update dialog can switch release notes between Chinese and English.

### Changed

- Later cancels an ongoing update download; once the package is ready, closing the dialog explains the update continues and MiaoRight relaunches automatically.

## [0.1.4] - 2026-11-27

### Added

- Added a live update status to the menu bar icon menu for checking, up-to-date, failure, and available-update states.
- The menu bar can install an available release directly and offers a separate release-notes shortcut.

### Changed

- Manual update checks now show a dedicated dialog with release notes and an update button; checks with no update show an up-to-date alert.
- The app now launches silently without opening the settings window; the settings window appears only when explicitly requested from the menu bar or Dock.
- The menu bar update action opens the update dialog directly instead of the settings window, and release notes appear only in the dialog.

### Removed

- Removed manual ZIP selection from the app update page. Updates always download the matching release asset.
- Removed the development-only update simulation switch and the local debug update package helper.

## [0.1.3] - 2026-11-25

### Added

- MiaoRight is now distributed as an open-source project under the MIT License.
- Public GitHub Releases support one-click update checks and in-place installation without GitHub authentication.
- Added a three-step installation guide and an in-app first-run checklist.

### Changed

- Updates can replace `/Applications/MiaoRight.app` from either a downloaded or user-selected ZIP after version, architecture, nested-extension, and certificate validation.
- The release pipeline builds arm64 natively and cross-compiles x86_64 on one Apple silicon runner.
- Added the MIT copyright notice to the app's General page, README files, and website footer.
- MIT copyright information now includes MiaoRight contributors and appears in the app and on the website.

### Fixed

- Fixed unreadable release-note text in dark mode.
- Improved Finder extension status feedback and removed duplicate settings-window creation.
- Added an Atom release-feed fallback so update checks continue when the GitHub API is rate-limited.
- Ensured the main window is created after cold launch and after update relaunch.

### Security

- Update packages must be signed by the stable MiaoRight Release identity before replacement.

## [0.1.2] - 2026-11-25

### Added

- Added DMG installers for Apple silicon and Intel Macs, including an Applications shortcut and installation instructions.
- Added a three-step installation guide and a first-run checklist in General settings.
- Added production update installation from a matching ZIP or a user-selected ZIP.

### Changed

- Production builds now replace `/Applications/MiaoRight.app` in place after validating the version, architecture, nested extensions, and release certificate.
- Finder extension checks now report ready, waiting to load, and disabled states clearly.
- Development and production distributions now use separate stable signing identities.
- The first switch from a development-signed build to the production release identity requires confirming system permissions and the login item again.

### Fixed

- Fixed the settings action potentially opening duplicate settings windows.
- Corrected the local macOS 26 workflow for Finder extensions that do not load when launched from a build directory.

[Unreleased]: https://github.com/legjs/MiaoRight/compare/v0.1.15...HEAD
[0.1.15]: https://github.com/legjs/MiaoRight/releases/tag/v0.1.15
[0.1.14]: https://github.com/legjs/MiaoRight/releases/tag/v0.1.14
[0.1.3]: https://github.com/legjs/MiaoRight/releases/tag/v0.1.3
[0.1.2]: https://github.com/legjs/MiaoRight/releases/tag/v0.1.2
