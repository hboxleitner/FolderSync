import Foundation

// A single paired traversal, with exact UTF-8 directory-entry keys.
// Direct pathname lookups can alias case/Unicode variants on some volumes.
struct FileAudit {
    var source = 0, target = 0, missing = 0, extra = 0, different = 0
    var sourceMetadata = 0, targetMetadata = 0
    var sourceTemporary = 0, targetTemporary = 0
    var sourceExcluded = 0, targetExcluded = 0
    var sourceDirectories = 0, targetDirectories = 0
    var sourceMounts = 0, targetMounts = 0
    var diagnostics = [String]()
    var omittedDiagnostics = 0
    var controlChanges: Int? = nil
    var controlMetadata = 0, controlFinder = 0, controlDirectoryTimes = 0
    var nasCompatibility = false
    var metadataDeferred = false
    var controlError: String? = nil
    var controlDiagnostics: [String] = []
    var omittedControlDiagnostics = 0
    var error: String? = nil
    var inventoryMatches: Bool {
        error == nil && source == target && sourceDirectories == targetDirectories && missing == 0 && extra == 0 && different == 0
    }
    var advisoryChanges: Int { controlMetadata + controlFinder + controlDirectoryTimes }
    var blockingChanges: Int { max(0, (controlChanges ?? 0) - (nasCompatibility ? advisoryChanges : 0)) }
    var hasAdvisories: Bool { nasCompatibility && advisoryChanges > 0 }
    var metadataOnlyNotice: Bool {
        inventoryMatches && controlError == nil && nasCompatibility && controlChanges != nil && blockingChanges == 0 && (hasAdvisories || metadataDeferred)
    }
    var matches: Bool {
        inventoryMatches && controlError == nil && blockingChanges == 0 && !hasAdvisories && !metadataDeferred
    }
    mutating func note(_ text: String) {
        if diagnostics.count < 200 { diagnostics.append(text) } else { omittedDiagnostics += 1 }
    }
    var logSummary: String {
        "Files: source=\(source), destination=\(target); directories: \(sourceDirectories)/\(targetDirectories); missing=\(missing), extra=\(extra), different=\(different)\n" +
        "Metadata files (included): \(sourceMetadata)/\(targetMetadata); temporary files (included): \(sourceTemporary)/\(targetTemporary); excluded root entries: \(sourceExcluded)/\(targetExcluded); skipped mount directories: \(sourceMounts)/\(targetMounts)\n" +
        "Read-only rsync control changes: \(controlChanges.map { String($0) } ?? "not run")\n" +
        "Control detail: AppleDouble=\(controlMetadata), Finder=\(controlFinder), directory timestamps=\(controlDirectoryTimes), blocking=\(blockingChanges); NAS compatibility=\(nasCompatibility)\n" +
        (metadataDeferred ? "Metadata-only transfer deferred; no writing rsync launched.\n" : "") +
        (controlError.map { "Control error: " + $0 + "\n" } ?? "") +
        (error.map { "Verification error: " + $0 + "\n" } ?? "") + diagnostics.joined(separator: "\n") + "\nOmitted diagnostics: \(omittedDiagnostics)\n"
    }
}
struct SyncPreview {
    var added = 0; var updated = 0; var deleted = 0; var other = 0
}
let excludedNames: Set<String> = [".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems", ".DocumentRevisions-V100", ".VolumeIcon.icns"]
private struct AuditEntry {
    let name: String
    let path: String
    let signature: String
    var directory: Bool { signature == "directory" }
    var supported: Bool { signature != "unsupported" }
}
private enum AuditSide { case source, target }
private func auditFailure(_ message: String) -> NSError {
    NSError(domain: "FolderSync.Audit", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}
func audit(_ s: Settings) -> FileAudit {
    var result = FileAudit()
    let fm = FileManager.default
    do {
        guard s.source.valid(), s.target.valid() else { throw auditFailure("Endpoint identity changed before verification") }
        func device(_ path: String) throws -> NSNumber {
            guard let d = try fm.attributesOfItem(atPath: path)[.systemNumber] as? NSNumber else { throw auditFailure("No filesystem device for " + path) }
            return d
        }
        let sourceDevice = try device(s.source.path), targetDevice = try device(s.target.path)
        // Cache only entries of directories currently being compared, not the entire tree.
        // Listing by path avoids URL enumerator/package and URL path conversion differences.
        // This is the Foundation-visible inventory; macOS may hide AppleDouble entries.
        // The separate raw metadata analysis and optional rsync control cover those entries.
        func list(_ folder: String?, _ relative: String, _ side: AuditSide, _ rootDevice: NSNumber) throws -> [Data: AuditEntry] {
            guard let folder = folder else { return [:] }
            let folderAttributes = try fm.attributesOfItem(atPath: folder)
            guard folderAttributes[.type] as? FileAttributeType == .typeDirectory,
                  let folderDevice = folderAttributes[.systemNumber] as? NSNumber, folderDevice == rootDevice else {
                throw auditFailure("Directory changed during verification: " + relative)
            }
            var entries = [Data: AuditEntry]()
            for name in try fm.contentsOfDirectory(atPath: folder) {
                let rel = relative.isEmpty ? name : relative + "/" + name
                if relative.isEmpty && excludedNames.contains(name) {
                    if side == .source { result.sourceExcluded += 1 } else { result.targetExcluded += 1 }
                    continue
                }
                let path = folder + (folder.hasSuffix("/") ? "" : "/") + name
                let a = try fm.attributesOfItem(atPath: path)
                let type = a[.type] as? FileAttributeType
                let signature: String
                if type == .typeDirectory {
                    guard let d = a[.systemNumber] as? NSNumber else { throw auditFailure("No filesystem device for directory " + rel) }
                    // rsync -x does not descend into another mounted filesystem.
                    // Do not mistake foreign device numbers on ordinary NAS files for mount boundaries.
                    if d != rootDevice {
                        if side == .source { result.sourceMounts += 1 } else { result.targetMounts += 1 }
                        result.note("Skipped mount (\(side)): \(String(reflecting: rel))")
                        // A skipped subtree is not proof of a complete mirror. Fail conservatively.
                        result.different += 1
                        continue
                    }
                    signature = "directory"
                    if side == .source { result.sourceDirectories += 1 } else { result.targetDirectories += 1 }
                } else {
                    if type == .typeRegular {
                        guard let size = a[.size] as? NSNumber else { throw auditFailure("No file size for " + rel) }
                        signature = "file:" + String(size.uint64Value)
                    } else if type == .typeSymbolicLink {
                        let destination = try fm.destinationOfSymbolicLink(atPath: path)
                        signature = "link:" + Data(destination.utf8).base64EncodedString()
                    } else { signature = "unsupported" }
                    let metadata = name.hasPrefix("._") || name == ".DS_Store"
                    let temporary = rel.split(separator: "/").contains(".~tmp~")
                    if side == .source {
                        result.source += 1
                        if metadata { result.sourceMetadata += 1 }; if temporary { result.sourceTemporary += 1 }
                    } else {
                        result.target += 1
                        if metadata { result.targetMetadata += 1 }; if temporary { result.targetTemporary += 1 }
                    }
                }
                let key = Data(name.utf8)
                guard entries[key] == nil else { throw auditFailure("Duplicate directory entry: " + rel) }
                entries[key] = AuditEntry(name: name, path: path, signature: signature)
            }
            return entries
        }
        func compare(_ source: String?, _ target: String?, _ relative: String, _ depth: Int) throws {
            guard depth < 1024 else { throw auditFailure("Directory nesting limit reached") }
            let left = try list(source, relative, .source, sourceDevice)
            let right = try list(target, relative, .target, targetDevice)
            for (key, a) in left {
                let b = right[key]
                let rel = relative.isEmpty ? a.name : relative + "/" + a.name
                if let b = b {
                    if a.signature != b.signature || !a.supported || !b.supported {
                        result.different += 1; result.note("Different: \(String(reflecting: rel)) [\(a.signature) / \(b.signature)]")
                    }
                } else { result.missing += 1; result.note("Missing: \(String(reflecting: rel))") }
                if a.directory || b?.directory == true {
                    try compare(a.directory ? a.path : nil, b?.directory == true ? b?.path : nil, rel, depth + 1)
                }
            }
            for (key, b) in right where left[key] == nil {
                let rel = relative.isEmpty ? b.name : relative + "/" + b.name
                result.extra += 1; result.note("Extra: \(String(reflecting: rel))")
                if b.directory { try compare(nil, b.path, rel, depth + 1) }
            }
        }
        try compare(s.source.path, s.target.path, "", 0)
        guard s.source.valid(), s.target.valid() else { throw auditFailure("Endpoint identity changed during verification") }
    } catch { result.error = error.localizedDescription }
    return result
}

// rsync 2.x/openrsync use 9-character itemized codes, modern rsync uses 11.
// A dry run with itemize-changes and without stats/progress is normally silent
// on a clean tree. Treat unknown diagnostic output as an unconfirmed check.
struct ControlDetail {
    var total = 0, metadata = 0, finder = 0, directoryTimes = 0
    var strictExistingMetadata = 0
    var ordinaryLines: [String] = [], advisoryLines: [String] = []
    mutating func recordLine(_ line: String, advisory: Bool) {
        if advisory { if advisoryLines.count < 200 { advisoryLines.append(line) } }
        else if ordinaryLines.count < 200 { ordinaryLines.append(line) }
    }
    func blockingLines(nasCompatibility: Bool) -> [String] {
        Array((ordinaryLines + (nasCompatibility ? [] : advisoryLines)).prefix(200))
    }
    func canDeferMetadata(estimatedFiles: Int64) -> Bool {
        total > 0 && total == strictExistingMetadata && Int64(total) == estimatedFiles
    }
}
func readRsyncControl(logURL: URL, offset: UInt64) throws -> Int {
    try readRsyncDetail(logURL: logURL, offset: offset).total
}
func readRsyncDetail(logURL: URL, offset: UInt64, allowStats: Bool = false) throws -> ControlDetail {
    let handle = try FileHandle(forReadingFrom: logURL)
    defer { try? handle.close() }
    try handle.seek(toOffset: offset)
    var changes = ControlDetail()
    var buffer = Data()
    func consume(_ data: Data) throws {
        let line = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty { return }
        if line.hasPrefix("*deleting ") {
            changes.total += 1
            let path = line.dropFirst(10).drop(while: { $0 == " " })
            // Exact escaped custom-folder-icon sidecar only. No ordinary
            // AppleDouble deletions are relaxed, and no path is opened here.
            let name = path.split(separator: "/").last ?? ""
            let iconSidecar = name == #"._Icon\#015"# && !path.hasSuffix("/")
            let finderHousekeeping = name == ".DS_Store" && !path.hasSuffix("/")
            let advisory = iconSidecar || finderHousekeeping
            if iconSidecar { changes.metadata += 1 }
            if finderHousekeeping { changes.finder += 1 }
            // Deliberately do not increment strictExistingMetadata: a deletion
            // must still force a normal transfer, even in fast mode.
            changes.recordLine(line, advisory: advisory)
            return
        }
        let chars = Array(line.utf8)
        if chars.count > 10, [UInt8(60), 62, 99, 104, 46].contains(chars[0]), [UInt8(102), 100, 76, 68, 83].contains(chars[1]),
           chars[9] == 32 || (chars.count > 12 && chars[11] == 32) {
            changes.total += 1
            let codeLength = chars[9] == 32 ? 9 : 11
            let code = Array(chars.prefix(codeLength))
            let path = String(decoding: chars.dropFirst(codeLength + 1), as: UTF8.self)
            let name = path.split(separator: "/").last ?? ""
            let previousAdvisories = changes.metadata + changes.finder + changes.directoryTimes
            // Only existing regular file size/time changes, not new files, links,
            // deletions, checksums or unknown flags. Keep the raw log for diagnosis.
            if code[0] == 62 && code[1] == 102 && code[2] == 46 &&
               code[3...4].allSatisfy({ [UInt8(46), 115, 116, 84].contains($0) }) &&
               code.dropFirst(5).allSatisfy({ $0 == 46 }) && !path.hasSuffix("/") {
                if name.hasPrefix("._") {
                    changes.metadata += 1
                    // Narrower than advisory classification: exact size/time flags,
                    // an actual change, and no raw control characters. Escaped paths
                    // are never used for filesystem operations.
                    if (code[3] == 115 || code[3] == 46) && (code[4] == 116 || code[4] == 84 || code[4] == 46),
                       code[3] != 46 || code[4] != 46,
                       name.count > 2, !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
                        changes.strictExistingMetadata += 1
                    }
                }
                else if name == ".DS_Store" { changes.finder += 1 }
            } else if code[0] == 46 && code[1] == 100 && code[2] == 46 && code[3] == 46 && code[4] == 116 && code.dropFirst(5).allSatisfy({ $0 == 46 }) {
                changes.directoryTimes += 1
            }
            changes.recordLine(line, advisory: changes.metadata + changes.finder + changes.directoryTimes > previousAdvisories)
            return
        }
        if allowStats, line.range(of: #"^(Number of files|Number of regular files transferred|Number of files transferred|Number of created files|Number of deleted files|Total file size|Total transferred file size|Literal data|Unmatched data|Matched data|File list size|File list generation time|File list transfer time|Total sent|Total received|Total bytes sent|Total bytes received): [0-9][0-9,.]*( B| bytes| seconds)?( \([a-z0-9, :]+\))?$"#, options: .regularExpression) != nil { return }
        if line == "sending incremental file list" || line == "sending file list" || line == "building file list ... done" || line == "done" { return }
        if line.range(of: #"^sent [0-9,.]+ bytes  received [0-9,.]+ bytes  [0-9,.]+ bytes/sec$"#, options: .regularExpression) != nil { return }
        if line.range(of: #"^total size is [0-9,.]+  speedup is [0-9,.]+( \(DRY RUN\))?$"#, options: .regularExpression) != nil { return }
        throw auditFailure("Unexpected rsync control output: " + String(line.prefix(512)))
    }
    while let chunk = try handle.read(upToCount: 65536), !chunk.isEmpty {
        buffer.append(chunk)
        var start = buffer.startIndex
        for i in buffer.indices where buffer[i] == 10 {
            try consume(Data(buffer[start..<i])); start = buffer.index(after: i)
        }
        if start != buffer.startIndex { buffer.removeSubrange(buffer.startIndex..<start) }
        guard buffer.count <= 262144 else { throw auditFailure("Oversized rsync control line") }
    }
    if !buffer.isEmpty { try consume(buffer) }
    return changes
}
