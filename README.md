# FolderSync

**Toolchain Compatibility Edition · macOS · 4.2.7 (local package)**

Native, lightweight and efficient one-way folder synchronization for macOS.

## Download für macOS / Download for macOS

[**⬇ FolderSync – DMG-Download / Download DMG**](https://github.com/hboxleitner/FolderSync/releases)

Apple Silicon & Intel · macOS 13+ · Privates Repository / private repository (GitHub login required).

Die DMG findest du nach Veröffentlichung unter **Assets** des jeweiligen Releases. / Once published, the DMG is available under **Assets** of the corresponding release.

## GUI preview / GUI-Vorschau

![FolderSync 4.2.0 – illustrative interface preview](docs/gui-preview-4.2.0.svg)

*Designvorschau auf Basis der getesteten Oberfläche von 4.2.0. Fiktive Pfade und Messwerte, kein echter macOS-Screenshot. / Illustrative mockup, not a captured screenshot.*

## Features / Funktionen

- Native SwiftUI/AppKit menu bar application for macOS 13+ (Apple Silicon and Intel).
- One-way folder mirroring, event-driven local source monitoring and scheduled checks.
- Local disks and mounted NAS shares (SMB, NFS, AFP).
- Optional delete-before mode, overall transfer progress, cancellation and verification.
- German and English interface, local settings, logs and configuration import/export.

**Important / Wichtig:** Destination-only files may be deleted. FolderSync is not a versioned backup. The source remains unchanged. Keep an independent backup.

## 4.1.7 verification

The new local package uses paired directory enumeration, consistent source/destination counts, separate metadata statistics and an optional read-only rsync post-check. Linux audit regression tests passed; user-reported macOS/QNAP inventory testing also passed.

## 4.1.9 metadata fast pass

Optional read-only deferral of existing AppleDouble-only transfers after a full run, requiring NAS compatibility and rsync verification, with checksum disabled. The status remains a warning; metadata may remain stale until a full run. No new exclusions. First run after restart and the next run after 24 hours require a full transfer. A user-reported QNAP test confirmed deferral of 792 AppleDouble entries; metadata equality and checksum verification remain unconfirmed.

## 4.2.0 status and history

Separate synchronization and inventory timestamps, warning-aware history icons, next full-sync eligibility and estimated deferred payload. Existing transfer behavior is unchanged. Linux regression tests passed; a user-reported macOS/QNAP fast pass confirmed the new status fields.

## 4.2.1 status refinement

Neutral presentation for confirmed metadata-only NAS advisories, explicit metadata-pending status and accessible log details. Copy and verification behavior unchanged. The GUI illustration depicts 4.2.0. Native 4.2.1 build pending.

## 4.2.2 usability

Native bilingual hover help, quiet NAS advisory presentation and a conditional error overview with bounded file diagnostics and full log access. Transfer decisions unchanged. Native macOS build pending.

## 4.2.3 metadata intelligence

Optional read-only analysis of visible AppleDouble files on both saved endpoints, with filesystem/protocol detection, cautious possible-orphan identification, logical sizes and bounded header classification. No deletion, merging or transfer-policy changes. Header inspection does not verify payloads or establish deletion safety. Native macOS build pending.

## 4.2.4 NAS metadata refinement

Narrow custom-icon sidecar advisory and high-contrast hover help. Copy/delete behavior unchanged. Native macOS build and GUI test pending.

## 4.2.7 compatibility and menu bar

Corrected interval countdown, hide-to-menu-bar button and SwiftUI compiler selection. Installation, countdown and button confirmed by the user on macOS. Current 4.2.7 screenshot pending.

## Repository status

Private development repository. The 4.2.0 GUI preview and updated documentation are present; the earlier 4.1.6 preview is retained. Full source snapshots and original binary icons through 4.2.7 still need to be imported. The version number above identifies the local package, not a fully backed-up Git revision. No public release or notarized DMG has been published.

See [CHANGELOG.md](CHANGELOG.md) for recent changes.
