# Changelog

## 4.2.7 — Toolchain Compatibility Edition (source import pending)
- SwiftUI compiler probe and Xcode selection for installer and DMG builder.
- User confirmed successful installation, corrected countdown and menu bar button on macOS.

## 4.2.6 — Menu Bar Edition (source import pending)
- Hide settings window without stopping synchronization; preserve unsaved settings.

## 4.2.5 — macOS Compatibility & Timer Edition (source import pending)
- Platform-aware inventory fixtures; POSIX read-only metadata enumeration.
- Independent periodic countdown and reset after successful synchronization.

## 4.2.4 — NAS Metadata Refinement Edition (source import pending)
- Exact escaped custom-folder-icon sidecar deletion (`._Icon\#015`) classified as NAS advisory only, with successful inventory and control required for neutral status. Other AppleDouble deletions remain blocking; strict mode unchanged.
- Icon deletions never qualify for fast-mode deferral; rsync arguments and transfer/delete behavior unchanged.
- High-contrast hover help using a non-interactive AppKit child panel, opaque dark background, white text and blue outline.
- Linux regression fixtures, Swift parser, shell syntax and ZIP integrity passed; native macOS compilation and hover behavior pending.

## 4.2.3 — Metadata Intelligence Edition (source import pending)
- On-demand read-only metadata analysis of saved source and destination, with filesystem/protocol detection and specific advice.
- Visible AppleDouble counts and logical sizes, exact-name matches, possible orphans and uncertain matches; bounded header inspection for resource fork, Finder and other nonempty entries.
- Bilingual separate analysis sheet, utility-priority background execution, cooperative cancellation and bounded diagnostic lists. No cleanup or transfer-policy changes.
- Existing inventory regression tests and new metadata fixtures passed on Linux; Swift syntax and archive integrity checked. Native macOS build pending.
- Header inspection is not payload verification; results are non-atomic snapshots, not proof of safe deletion or metadata equality. NAS protocol detection does not identify server disk format.

## 4.2.2 — Usability Edition (source import pending)
- German/English native hover help for options, controls and status fields.
- Confirmed NAS advisory-only counts moved out of the primary status panel; metadata pending remains explicit and full logs remain available.
- Conditional error overview for blocking differences and failed verification, with bounded diagnostic lists and full log access.
- Existing transfer and verification decisions retained; rsync parser additionally collects bounded diagnostic lines without changing classification.
- Swift syntax, Linux regression fixtures, shell syntax and archive integrity checked; native macOS build pending.

## 4.2.1 — Status Refinement Edition (source import pending)
- Qualified, neutral inventory status for verified NAS advisory-only results; metadata remains explicitly pending, with details in logs.
- Compact metadata notice and tooltip; neutral fast-pass history icon and menu bar information indicator.
- Blocking differences, strict-mode deviations and incomplete checks are not downgraded. Transfer and verification decisions unchanged.
- Swift syntax and Linux regression fixtures passed; native macOS build pending.

## 4.2.0 — NAS Status Edition (source import pending)
- Distinct history icons for success, warnings, deferred metadata, cancellation and errors; backward-compatible history decoding.
- Separate persisted timestamps for completed regular synchronization and confirmed inventory, scoped to the endpoint pair.
- Next full-sync eligibility deadline shown when fast mode is active; execution occurs on the next run after the deadline or restart.
- Estimated deferred payload shown separately from measured network traffic.
- Transfer, deletion and verification behavior unchanged. Swift parser, Linux audit/history fixtures and ZIP integrity checks passed; native macOS build pending.

## 4.1.9 — NAS Efficiency Edition (source import pending)
- Optional metadata fast pass, disabled by default, requiring NAS compatibility, read-only verification and checksum disabled.
- After a verified full transfer in the current app session, defer a subsequent transfer only if the read-only plan reports exclusively existing AppleDouble size/time changes with matching transfer counts. A fresh inventory and rsync control still run; status remains a warning.
- New files, deletion, ordinary file changes, unknown output and count mismatches retain the normal transfer path. First run after restart and the next run after 24 hours require a full transfer.
- No new file exclusions. Metadata may remain stale until a full run; underlying SMB representation not fixed.
- Linux parser and inventory fixtures passed; macOS compilation and QNAP performance testing remain pending.

## 4.1.8 — NAS Compatibility Edition (source import pending)
- Separate inventory and read-only rsync verification results.
- Optional network-share compatibility mode classifies AppleDouble size/time changes, Finder housekeeping and directory timestamps as visible warnings, not full success.
- Ordinary data differences, new metadata files, AppleDouble deletions and unexpected control output remain blocking.
- Transfer and deletion flags unchanged; repeated metadata transfers not yet eliminated.
- Swift syntax, Linux audit regression tests and archive integrity checked; macOS/QNAP runtime testing pending.

## 4.1.7 — NAS Verification Edition (source import pending)
- Paired directory enumeration with identical counting rules and exact UTF-8 filename matching.
- Require consistent file, link and directory counts; detect missing/extra entries, empty directories, different sizes and symlink targets.
- Count metadata and temporary entries separately without changing rsync copy/delete rules.
- Fail verification on unreadable directories, unsupported entries, unexpected mount boundaries or remaining changes.
- Optional read-only rsync post-check using the existing checksum preference; off by default.
- Regression fixtures pass on Linux; native macOS build and NAS validation remain outstanding.

## 4.1.6 — Performance Edition
- Green estimated overall progress instead of animated per-file bar.
- Centered terracotta cancellation button; current filename as text.
- Read-only rsync estimate, one-second UI updates, averaged transfer rate and elapsed time.
- Existing NAS checks, delete-before preference and post-transfer audit retained.

## 4.1.5
- Language selector label; one previous app backup retained by installer.
- Copy complete selected log to clipboard.
- Delete-before default enabled on upgrade; remains optional.

## 4.1.4
- Optional delete-before mode to free destination space before copying.

## 4.1.3
- Menu bar tooltip, About dialog, manual language selection.

## 4.1.2 / 4.1.1
- NAS filesystem identity support and Swift/C mount bridge build fix.

## 4.1
- Adaptive event batching, file stability sampling, bounded audit cache, mount/wake observation and energy-aware process priority.

## 4.0.1
- Local Edition; removed mass-deletion threshold and in-app GitHub integration.

Version tags will be created after the corresponding full source imports.
