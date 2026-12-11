# FolderSync 4.2.7 — macOS
Native one-way folder mirroring (macOS 13+, Apple Silicon and Intel). Existing bundle ID and settings are retained. The source is not modified; destination-only entries may be deleted. **Not a versioned backup.**

## Installation / Installation
- Quit the old app. Run `Installieren.command` on macOS with Apple Command Line Tools installed. This builds locally and installs into `~/Applications`.
- Optional: run `Build-DMG.command` on macOS to build a universal, ad-hoc-signed DMG in `dist/`. Do not keep two running copies; if installing from the DMG into `/Applications`, first quit and remove the old app in `~/Applications` after backing it up. Check login items after moving the app.
- Die DMG ist nicht notarisiert. Der lokale Installer bleibt verfügbar. Eine echte macOS-Kompilierung ist vor dem produktiven Einsatz erforderlich.

## Changes / Änderungen
- No mass-deletion threshold. Destination-only files are deleted during normal mirroring. Existing endpoint identity checks and initial path-change confirmation remain. Local updates only.
- German and English main interface, menus, common statuses and controls use the selected language or preferred system language. Technical rsync output, some detailed dialogs and dynamic diagnostics remain in their original language.
- Source split into Models, Controller, Views, Localization and main.
- Since 4.1.7, paired directory listing replaces the old streaming audit/cache; no full tree inventory is kept in RAM. Preview parser processes chunks without repeatedly shifting each line. Performance not benchmarked.
- Existing event monitoring, intervals, checksum option, cancellation, countdown, log viewer (10 logs), history (500 entries), configuration export/import and Finder shortcuts retained.

## Test status
Swift parser, shell syntax and plist/archive validation; the isolated production FileAudit.swift and control parser have also been compiled and tested on Linux using fixture endpoints. Run `bash Tests/Run-Tests.command` for these tests. AppKit/SwiftUI type checking, native UUID/mount checks, macOS runtime, DMG creation, and performance benchmarks require macOS. Test add/edit/delete, mass deletion, cancel, disconnected volumes, Unicode names and large directories before real use.

## 4.1 Performance
- File-event batches use adaptive quiet periods (3/5/8 seconds). Up to 512 reported paths are sampled for regular file size, modification time and inode, then rechecked after 3 seconds if changed. This is a heuristic, not a file-close guarantee; large bursts, unreported paths and manual/periodic runs may not receive individual stability checks. Sustained activity can defer automatic event-triggered sync.
- Historical: the 4.1–4.1.6 audit cached up to 8192 source relative paths only within the current audit to avoid redundant reverse lookups; no persistent cache or skipped full rsync scan. Concurrent changes can invalidate a scan; subsequent events and periodic runs remain necessary.
- Workspace mount/unmount/wake notifications and retry intervals of 5–60 seconds for missing endpoints; existing one-second identity checks during transfer remain.
- No broad user-initiated activity assertion during background transfers; optional idle-system-sleep assertion only while rsync runs. macOS controls App Nap. Automatic rsync uses nice +10 in energy saver mode; manual runs use normal priority.
- Settings now stage options (including login, energy saver, checksum and sleep protection) until Save & sync. The centered action is gray when unchanged and blue for unsaved settings; still clickable in both states. Menu actions retain their immediate behavior.
- No GitHub integration or mass-deletion threshold. Existing path-change confirmation remains.

## 4.1.1 NAS support
- Mount SMB, NFS or AFP shares in Finder before selecting a folder. Network endpoints use kernel-reported filesystem type, mount source (hashed), mount point and relative path instead of UUID/inode. Local endpoints retain UUID/inode checks. Existing settings decode unchanged.
- A disconnected share or different mount source fails identity checks; reconnect under the same mount path and account. A different mount name or account requires reselection. Existing reconnect checks remain. No automatic NAS login or credentials stored.
- Network sources use scheduled checks; FSEvents is retained for local sources, including when the destination is a NAS. Remote notifications are not guaranteed. Network calls may block while a server is unresponsive.
- Same-share overlap checks use mount identifiers; server aliases, DFS and different exports of the same storage cannot always be recognized. Never select overlapping directories through aliases. Network identity does not prove that the server has not replaced a directory under the same path. Unmount races cannot be eliminated entirely.
- Test on a dedicated NAS folder before real use: add/change/delete, disconnect/reconnect, same-name local mount fallback, wrong share, restart and large file transfer. No mass-deletion threshold or GitHub integration.

## 4.1.2
Fix NAS build: use a small C inline bridge for statfs to avoid Swift name ambiguity. Both installer and universal DMG build import the bridge header. No changes to sync behavior. macOS compilation and NAS runtime tests pending.

## 4.1.3
- Native macOS tooltip on menu bar hover: status, last sync, source/destination names, current file progress when available. No additional polling.
- About dialog from settings and menu bar.
- Immediate language selector (System / Deutsch / English), stored locally independently of sync settings. Existing technical messages may remain in German.
- NAS logic unchanged.

## 4.1.4
- Optional delete-before mode (default off), saved with settings and portable config. Uses rsync --delete-before instead of --delete-after; dry runs remain non-writing. Frees space occupied by destination-only files before copying; interrupted transfers may leave destination incomplete. --delay-updates remains enabled and requires temporary space for changed files. No mass-deletion threshold.

## 4.1.5
- System language choice displayed as Sprache / Language; Deutsch and English remain selectable.
- Installer retains one previous app backup; only matching FolderSync backup bundles are pruned after successful installation. Settings and logs are untouched.
- Copy button copies the entire selected log, including sections not currently visible. Full log is loaded into memory only on demand.
- Delete-before enabled by default on upgrade (new preference key); can still be disabled explicitly. Existing imports with an explicit deleteFirst value honor that value. Temporary space for changed files is still required.

## 4.1.6
- Centered terracotta cancellation button; static menu-bar icon during transfer; one-second progress updates, fixed-width digits and no per-file progress animation.
- Read-only rsync dry-run statistics estimate the count and logical size of regular files to transfer, with the same options as the real run (including checksums). The estimate adds a tree scan and may be slow on NAS; no deletion threshold is applied. A failed estimate run stops the transfer and is logged.
- Overall progress derives from accumulated per-file rsync progress, capped below 100% until verification. If the estimate is missing or observed transfer exceeds it, no percentage is shown. Concurrent changes may make the estimate inaccurate. Estimated logical transfer rate averages up to six seconds of observed progress; not a measurement of network link speed. Phase text is based on observable rsync output; rsync may not report every phase. Zero-file and unsupported output use text rather than a fake percentage.
- Cancellation works during the read-only planning and real transfer; the existing read-only post-transfer audit runs to completion. The previous deletion-order option, NAS identity checks, settings, log retention and local installation remain unchanged.

## 4.1.7 — NAS Verification
- Replaces the old URL-enumerator / direct-path audit and 8192-entry cache with a paired, explicit directory listing. Exact UTF-8 name keys match the actual entries rather than relying on case-insensitive lookup. Counts files, links and directories on both sides; no persistent cache. Metadata is included in totals and shown separately; temporary files remain included. Root exclusions are shared with rsync. Foreign mount directories, unsupported file types, read errors and inconsistent counts prevent a success result.
- Audit logs counts, up to 200 escaped relative mismatch paths, skipped mount directories, metadata and temporary file counts and any read error. An interrupted or failed audit may have partial counts; no green success indicator. No metadata files are automatically excluded or deleted by this change.
- Optional additional read-only rsync control, off by default, uses the same transfer rules including checksum if selected. Any reported remaining itemized change or nonzero status prevents success. May take longer on a NAS. The actual copying/deletion options are unchanged.
- Comparison is not an atomic snapshot. Exact Unicode/case spelling differences may be reported even on case-insensitive volumes. Memory use depends on the largest directory and active traversal depth, not the entire tree. File contents are not read by the inventory audit. Native macOS/SMB testing required.

## 4.1.8 — NAS Compatibility
- Optional NAS compatibility mode (off by default) categorizes read-only control results for network endpoints. Existing AppleDouble size/time differences, Finder housekeeping and directory timestamps are displayed separately. Unknown output, new files, AppleDouble deletions, checksum changes and actual data differences still block verification. Metadata differences remain an amber warning, not full success.
- Inventory and rsync control results displayed independently. No change to transfer flags, exclusions or deletion behavior; repeated metadata transfers are not yet eliminated. Native macOS/QNAP tests required.

## 4.1.9 — NAS Efficiency
- Optional metadata fast pass, disabled by default. Requires NAS compatibility and read-only control enabled, checksum disabled, and a previous completed full transfer plus nonblocking verification for the same endpoints during this app session within 24 hours.
- The ordinary dry-run estimate is itemized when eligible. Only a strictly parsed list of existing AppleDouble size/time differences, with an exact match to the estimated transfer count, permits deferral. No writing rsync is launched in that case. An independent inventory and fresh read-only control still run; the result remains a warning, not full success. Other changes, deletions, new files, unknown output and incompatible rsync output fall back to normal transfer.
- No exclusions or copy/delete flag changes. Metadata can remain stale until a full sync; disable the switch to force a full sync now. After restart or expiry of 24 hours a full run is required. This is a conservative opt-in mitigation, not a fix of the underlying SMB/AppleDouble representation or a byte-level verification.
- Native macOS/QNAP testing required.

## 4.2.0 — NAS Status Edition
- Distinct history icons for success, warnings, deferred metadata, cancellation and errors; old history remains readable without guessing whether old warning entries were deferred.
- Separate timestamps for completed regular synchronization (including advisory-only runs) and confirmed inventory; a deferred run does not update the transfer timestamp. New timestamps start with the first 4.2.0 run and are stored locally for the configured endpoint pair.
- Next full sync eligibility deadline shown when fast mode is active; actual execution is on the next run after the deadline, or after restart. No extra timer.
- Estimated deferred payload shown, not measured network savings. Metadata may remain stale. Transfer, deletion and verification logic unchanged.

## 4.2.1 — Status Refinement Edition
- Advisory-only NAS results use a neutral information indicator and a clearly qualified inventory status; full synchronization success remains distinct.
- Nonblocking metadata counts and deferred payload are shown discreetly; log details remain available. Strict mode, incomplete inventory, control errors and blocking changes retain their warning/error presentation.
- Compact metadata fast-pass explanation and neutral fast-pass history icon. Transfer, deletion, verification and scheduling decisions are unchanged.

## 4.2.2 — Usability Edition
Native German/English hover help; confirmed NAS advisory counts are confined to logs. A separate error overview displays blocking counts, audit diagnostics and failed checks. No change to transfer or verification decisions. Metadata pending remains explicit; no checksum guarantee.

## 4.2.3 — Metadata Intelligence Edition
The optional Metadata Analysis sheet reads the saved source and destination on demand in a utility queue. Detects the mounted filesystem/protocol, visible regular AppleDouble files, logical sizes, exact-name matches, possible orphans and uncertain matches. Bounded header/entry-table inspection identifies nonempty resource fork, Finder and other entries; does not validate payload content. Lists up to 100 possible orphans and 100 diagnostics per side. Does not follow symlink entries or cross other directory mount devices; same root exclusions as the inventory. No deletion, dot_clean, writes, or synchronization policy changes. Analysis is a non-atomic snapshot, not an equality or cleanup-safety check; server may hide metadata. Cancellation is cooperative; slow NAS reads may delay it. Only saved unchanged paths can be analyzed.

## 4.2.4 — NAS Metadata Refinement Edition

- Exact escaped `._Icon\#015` deletion is a NAS advisory only, with successful inventory and control checks required for the neutral status. Other AppleDouble deletions remain blocking. Strict mode is unchanged.
- Icon deletions never qualify for fast-mode deferral. No changes to rsync arguments or actual copy/delete operations.
- Hover help uses a high-contrast, opaque, non-interactive AppKit panel with white text, dark background, border and delay. Existing native tooltip accessibility remains available via the accessibility hint.
- Native macOS compilation and hover behavior require a Mac test.

## 4.2.5 — macOS Compatibility Edition

- Inventory tests account for Foundation's documented platform-specific AppleDouble visibility while still requiring exact ordinary file and metadata counts. The production inventory behavior and all rsync arguments are unchanged.
- Read-only metadata analysis uses POSIX directory enumeration to include visible filesystem AppleDouble entries, with error reporting and device/no-follow checks. It cannot prove deletion safety or metadata equality.
- Native macOS tests and DMG build must pass before publishing.

- Periodic countdown displays only the periodic timer, not the event debounce. Successful real runs (including verified NAS advisories and fast passes) reset the interval from completion. Saving settings or resuming restarts the schedule; dry runs and failures do not reset it. Wake retains the existing endpoint recheck behavior. Timer tolerance can delay execution slightly, and file stability, busy state or unavailable endpoints can defer a run.

## 4.2.6 — Menu Bar Edition

- Bilingual bottom button hides only the settings window using AppKit `orderOut`. It remains enabled during synchronization. The menu bar Settings action reopens the existing window, preserving unsaved drafts.
- The window-only display refresh timer stops while hidden and resumes on reopening; synchronization, monitoring, and periodic scheduling are unchanged. Existing close/minimize behavior and other windows are unchanged.
- High-contrast hover help explains the action. Native macOS GUI testing remains required.

## 4.2.7 — Toolchain Compatibility Edition

Installer und DMG-Build prüfen SwiftUI @State vorab und versuchen bei Fehlern ein lokal installiertes vollständiges Xcode (nur für den jeweiligen Prozess). Keine globale Änderung von xcode-select. Ohne funktionierenden Compiler wird vor dem Austausch der vorhandenen App abgebrochen. Native macOS-Prüfung ausstehend.
