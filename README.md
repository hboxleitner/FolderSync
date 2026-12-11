# FolderSync

**NAS Status Edition · macOS · 4.2.0 (local package)**

Native, lightweight and efficient one-way folder synchronization for macOS.

## GUI preview / GUI-Vorschau

![FolderSync 4.1.6 – illustrative interface preview](docs/gui-preview.svg)

*Designvorschau auf Basis der Oberfläche von 4.1.6. Fiktive Pfade und Messwerte, kein echter macOS-Screenshot. / Illustrative mockup, not a captured screenshot.*

## Features / Funktionen

- Native SwiftUI/AppKit menu bar application for macOS 13+ (Apple Silicon and Intel).
- One-way folder mirroring, event-driven local source monitoring and scheduled checks.
- Local disks and mounted NAS shares (SMB, NFS, AFP).
- Optional delete-before mode, overall transfer progress, cancellation and verification.
- German and English interface, local settings, logs and configuration import/export.

**Important / Wichtig:** Destination-only files may be deleted. FolderSync is not a versioned backup. The source remains unchanged. Keep an independent backup.

## 4.1.7 verification

The new local package uses paired directory enumeration, consistent source/destination counts, separate metadata statistics and an optional read-only rsync post-check. The existing GUI preview below/above depicts 4.1.6; the new version has additional verification details. Linux audit regression tests passed; macOS compilation and real NAS testing remain pending.

## 4.1.9 metadata fast pass

Optional read-only deferral of existing AppleDouble-only transfers after a full run, requiring NAS compatibility and rsync verification, with checksum disabled. The status remains a warning; metadata may remain stale until a full run. No new exclusions. First run after restart and the next run after 24 hours require a full transfer. Native macOS/QNAP testing is pending.

## 4.2.0 status and history

Separate synchronization and inventory timestamps, warning-aware history icons, next full-sync eligibility and estimated deferred payload. Existing transfer behavior is unchanged. Linux regression tests passed; native macOS testing pending.

## Repository status

Private development repository. The 4.1.6 GUI preview and updated documentation are present. Full source snapshots and original binary icons through 4.2.0 still need to be imported. The version number above identifies the local package, not a fully backed-up Git revision. No public release or notarized DMG has been published.

See [CHANGELOG.md](CHANGELOG.md) for recent changes.
