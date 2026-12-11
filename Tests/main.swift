import Foundation

let fm = FileManager.default
let work = fm.temporaryDirectory.appendingPathComponent("foldersync-audit-tests-" + UUID().uuidString)
try fm.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: work) }
let src = work.appendingPathComponent("source")
let dst = work.appendingPathComponent("destination")
try fm.createDirectory(at: src, withIntermediateDirectories: true)
try fm.createDirectory(at: dst, withIntermediateDirectories: true)
let settings = Settings(source: Endpoint(path: src.path), target: Endpoint(path: dst.path))
func put(_ root: URL, _ path: String, _ text: String = "abcd") throws {
    let file = root.appendingPathComponent(path)
    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
}
func check(_ expression: @autoclosure () -> Bool, _ label: String) {
    guard expression() else {
        FileHandle.standardError.write(Data(("FAIL: " + label + "\n").utf8))
        exit(1)
    }
    print("PASS: " + label)
}
for root in [src,dst] {
    try put(root, "pictures/a.jpg")
    try put(root, "pictures/._a.jpg", "metadata")
    try put(root, "pictures/.DS_Store", "finder")
    try put(root, "pictures/.~tmp~/partial", "temp")
    try put(root, "catalog.app/Contents/Resources/resource")
    try put(root, "hidden/.hidden")
    try fm.createDirectory(at: root.appendingPathComponent("empty"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: root.appendingPathComponent("link").path, withDestinationPath: "pictures/a.jpg")
}
try put(src,".Spotlight-V100/index","different")
let equal = audit(settings)
check(equal.matches, "matching nested tree, hidden files, package contents, empty folder, symlink and excluded root")
// Inventory intentionally retains the production Foundation view. Darwin may
// omit ._ entries (Apple documentation for contentsOfDirectory(atPath:)).
// Assert every other fixture is present and allow only this specific difference.
let sourceNames = Set(try fm.contentsOfDirectory(atPath: src.appendingPathComponent("pictures").path))
let targetNames = Set(try fm.contentsOfDirectory(atPath: dst.appendingPathComponent("pictures").path))
let requiredNames: Set<String> = ["a.jpg", ".DS_Store", ".~tmp~"]
let withSidecar = requiredNames.union(["._a.jpg"])
FileHandle.standardError.write(Data("INFO: Foundation fixture source=\(sourceNames.sorted()), target=\(targetNames.sorted()); audit=\(equal.logSummary)\n".utf8))
check(sourceNames == targetNames && (sourceNames == requiredNames || sourceNames == withSidecar), "Foundation listing: only AppleDouble visibility may differ by platform")
let visibleSidecar = sourceNames.contains("._a.jpg") ? 1 : 0
#if !os(macOS)
check(visibleSidecar == 1, "Linux fixture exposes AppleDouble sidecar")
#endif
let expectedFiles = 6 + visibleSidecar
let expectedMetadata = 1 + visibleSidecar
print("INFO: Foundation AppleDouble visible=\(visibleSidecar); files=\(equal.source)/\(equal.target); metadata=\(equal.sourceMetadata)/\(equal.targetMetadata); temporary=\(equal.sourceTemporary)/\(equal.targetTemporary)")
check(equal.source == expectedFiles && equal.target == expectedFiles && equal.sourceMetadata == expectedMetadata && equal.targetMetadata == expectedMetadata && equal.sourceTemporary == 1 && equal.targetTemporary == 1, "same file and metadata counts; temporary file included")
check(equal.sourceExcluded == 1 && equal.targetExcluded == 0, "excluded root entries counted separately")
try put(dst, "extra.txt")
let extra = audit(settings)
check(!extra.matches && extra.extra == 1 && extra.target == expectedFiles + 1, "extra file detected and counted")
try fm.removeItem(at: dst.appendingPathComponent("extra.txt"))
try fm.removeItem(at: dst.appendingPathComponent("pictures/a.jpg"))
try put(dst,"pictures/b.jpg")
let differentPaths = audit(settings)
check(!differentPaths.matches && differentPaths.source == differentPaths.target && differentPaths.extra == 1 && differentPaths.missing == 1, "equal totals but different names fail")
try fm.removeItem(at: dst.appendingPathComponent("pictures/b.jpg"))
try put(dst,"pictures/a.jpg","longer")
check(audit(settings).different == 1 && !audit(settings).matches, "different file size fails")
try put(dst,"pictures/a.jpg")
try fm.removeItem(at: dst.appendingPathComponent("empty"))
check(!audit(settings).matches && audit(settings).sourceDirectories != audit(settings).targetDirectories, "missing empty directory detected")
try fm.createDirectory(at: dst.appendingPathComponent("empty"), withIntermediateDirectories: true)
try fm.removeItem(at: dst.appendingPathComponent("link"))
try fm.createSymbolicLink(atPath: dst.appendingPathComponent("link").path, withDestinationPath: "pictures/other.jpg")
check(!audit(settings).matches, "different symlink target fails")
try fm.removeItem(at: dst.appendingPathComponent("link"))
try fm.createSymbolicLink(atPath: dst.appendingPathComponent("link").path, withDestinationPath: "pictures/a.jpg")
try fm.moveItem(at: dst.appendingPathComponent("pictures/a.jpg"), to: dst.appendingPathComponent("pictures/rename-temp"))
try fm.moveItem(at: dst.appendingPathComponent("pictures/rename-temp"), to: dst.appendingPathComponent("pictures/A.JPG"))
check(!audit(settings).matches, "case-spelling difference is not silently accepted")
try fm.moveItem(at: dst.appendingPathComponent("pictures/A.JPG"), to: dst.appendingPathComponent("pictures/rename-temp"))
try fm.moveItem(at: dst.appendingPathComponent("pictures/rename-temp"), to: dst.appendingPathComponent("pictures/a.jpg"))
check(audit(settings).matches,"restored tree verifies")
check(!FileAudit(source: 768, target: 3391).matches, "regression: old inconsistent counts cannot pass")
check(!FileAudit(controlChanges: 1).matches, "remaining rsync changes cannot pass")
check(!audit(Settings(source: Endpoint(path: src.path,available: false),target: Endpoint(path: dst.path))).matches, "unavailable endpoint fails")
for i in 0..<210 { try put(dst,"extra/\(i)") }
let many = audit(settings)
check(many.extra == 211 && many.diagnostics.count == 200 && many.omittedDiagnostics == 11, "diagnostic cap does not truncate counts")
let log = work.appendingPathComponent("control.log")
func checkOutput(_ input: String, _ expected: Int) throws {
    try Data(input.utf8).write(to: log)
    let n = try readRsyncControl(logURL: log, offset: 0)
    check(n == expected, "control parser: \(expected) itemized changes")
}
try checkOutput("",0)
try checkOutput(".d..t.... ./\n>f+++++++ new\n*deleting extra\n",3)
try checkOutput(".d..t...... ./\n>f+++++++++ new\n*deleting   extra\n",3)
try Data("rsync: unexpected output\n".utf8).write(to: log)
var rejected = false
do { _ = try readRsyncControl(logURL: log, offset: 0) } catch { rejected = true }
check(rejected,"unrecognized control diagnostics fail closed")
// Exercise the exact parser on real rsync output where available.
if fm.isExecutableFile(atPath: "/usr/bin/rsync") {
    try fm.removeItem(at: dst.appendingPathComponent("extra"))
    let handle = try FileHandle(forWritingTo: log); try handle.truncate(atOffset: 0)
    let proc = Process(); proc.executableURL = URL(fileURLWithPath: "/usr/bin/rsync")
    proc.arguments = ["-rltx", "--links", "--delete-before", "--delay-updates", "--itemize-changes", "--dry-run", "--exclude=/.Spotlight-V100", "--", src.path + "/", dst.path + "/"]
    proc.standardOutput = handle; proc.standardError = handle
    try proc.run(); proc.waitUntilExit(); try handle.close()
    check(proc.terminationStatus == 0,"real rsync dry run exit status")
    let actual = try readRsyncControl(logURL: log, offset: 0)
    check(actual >= 0,"real rsync output accepted by verification parser")
}
print("All audit tests passed. Native UUID/mount checks and GUI are not tested by this fixture.")

try Data(">f.st.... folder/._photo.jpg\n*deleting folder/.DS_Store\n.d..t.... folder/\n>f.st.... photo.jpg\n>f+++++++ ._new\n*deleting ._old\n".utf8).write(to: log)
let detail = try readRsyncDetail(logURL: log, offset: 0)
check(detail.total == 6 && detail.metadata == 1 && detail.finder == 1 && detail.directoryTimes == 1, "NAS classification keeps ordinary data, new metadata and AppleDouble deletions blocking")
var advisory = FileAudit(controlChanges: 794)
advisory.controlMetadata = 792; advisory.controlFinder = 1; advisory.controlDirectoryTimes = 1
check(advisory.blockingChanges == 794 && !advisory.matches, "strict mode remains strict")
advisory.nasCompatibility = true
check(advisory.inventoryMatches && advisory.blockingChanges == 0 && advisory.hasAdvisories && !advisory.matches, "NAS advisories remain visible, never full success")
advisory.controlError = "failed"
check(!advisory.matches, "control error never passes")

// The metadata-only optimization is stricter than the advisory classifier.
func planDetail(_ text: String) throws -> ControlDetail {
    try Data(text.utf8).write(to: log)
    return try readRsyncDetail(logURL: log, offset: 0, allowStats: true)
}
let simulatedPlan = (0..<791).map { ">f.st.... folder/._photo\($0).jpg\n" }.joined() + ">f.st.... folder/._Icon\\#015\n" + "Number of files: 4270\nNumber of files transferred: 792\nTotal file size: 66042806730 B\nTotal transferred file size: 132000000 B\nUnmatched data: 0 B\nMatched data: 0 B\nFile list size: 432812 B\nFile list generation time: 0.090 seconds\nFile list transfer time: 0.078 seconds\nTotal sent: 442069 B\nTotal received: 9128 B\n\nsent 442069 bytes  received 9128 bytes  84413 bytes/sec\ntotal size is 66042806730  speedup is 146372.44\n"
let metadataOnly = try planDetail(simulatedPlan)
check(metadataOnly.canDeferMetadata(estimatedFiles: 792), "792 existing AppleDouble changes and stats allow read-only fast pass")
check(!metadataOnly.canDeferMetadata(estimatedFiles: 793), "mismatching transfer count forces regular transfer")
for ordinary in [">f.st.... photo.jpg", ">f+++++++ folder/._new", "*deleting folder/._old", "*deleting folder/.DS_Store", ".d..t.... folder/", ">fcst.... folder/._photo", ">f....... folder/._photo", ">f.ts.... folder/._photo"] {
    let mixed = try planDetail(">f.st.... folder/._existing\n" + ordinary + "\n")
    check(!mixed.canDeferMetadata(estimatedFiles: 2), "regular transfer required for \(ordinary)")
}
let modernMetadata = try planDetail(">f.st...... folder/._photo\n")
check(modernMetadata.canDeferMetadata(estimatedFiles: 1), "modern rsync itemized code supported")
let noChanges = try planDetail("")
check(!noChanges.canDeferMetadata(estimatedFiles: 0), "empty plan does not trigger deferral")
var unknownPlanRejected = false
do { _ = try planDetail(">f.st.... ._photo\nrsync: unexpected error\n") } catch { unknownPlanRejected = true }
check(unknownPlanRejected, "unknown diagnostics force regular transfer")
var deferredAudit = FileAudit(controlChanges: 0)
deferredAudit.metadataDeferred = true
check(deferredAudit.inventoryMatches && !deferredAudit.matches, "deferred metadata never produces full success even if control is clean")

// History compatibility and separation of write and read-only timestamps.
do {
    let legacy = """
    {"id":"D0C27F91-79B4-413B-974B-CFDD77860800","date":0,"duration":26,"source":"a","target":"b","result":"Metadatenabweichungen","dry":false,"checksum":false}
    """
    let old = try JSONDecoder().decode(HistoryEntry.self, from: Data(legacy.utf8))
    precondition(old.severity == "warning" && old.deferredBytes == nil)
    let fast = HistoryEntry(date: Date(), duration: 26, source: "a", target: "b", result: "Metadaten-Schnelllauf", dry: false, checksum: false, deferredBytes: 131732288, deferredEntries: 792)
    precondition(fast.severity == "warning" && fast.symbol == "bolt.circle.fill")
    let decoded = try JSONDecoder().decode(HistoryEntry.self, from: JSONEncoder().encode(fast))
    precondition(decoded.deferredBytes == 131732288 && decoded.deferredEntries == 792)
    var display = RunDisplay(endpointKey: Data([1]))
    let first = Date(timeIntervalSince1970: 100), second = Date(timeIntervalSince1970: 200)
    display.record(at: first, transfer: true, inventory: true, deferredBytes: nil, deferredEntries: nil)
    display.record(at: second, transfer: false, inventory: true, deferredBytes: 131732288, deferredEntries: 792)
    precondition(display.lastTransfer == first && display.lastInventory == second)
    let restored = try JSONDecoder().decode(RunDisplay.self, from: JSONEncoder().encode(display))
    precondition(restored.lastTransfer == first && restored.deferredBytes == 131732288)
    print("PASS: legacy history, warning icons, read-only timestamps and persisted deferred payload")
} catch { fatalError("History regression: \(error)") }

// Presentation must not downgrade real errors or strict-mode differences.
var notice = FileAudit(controlChanges: 792)
notice.controlMetadata = 792
check(!notice.metadataOnlyNotice, "strict mode is not neutral")
notice.nasCompatibility = true
check(notice.metadataOnlyNotice && !notice.matches, "metadata-only notice is distinct from full success")
notice.metadataDeferred = true
check(notice.metadataOnlyNotice && !notice.matches, "deferred metadata remains incomplete")
notice.controlChanges = 793
check(!notice.metadataOnlyNotice, "blocking differences are not neutral")
notice.controlChanges = 792
notice.controlError = "failed"
check(!notice.metadataOnlyNotice, "control errors are not neutral")
notice.controlError = nil
notice.missing = 1
check(!notice.metadataOnlyNotice, "inventory differences are not neutral")
notice.missing = 0
notice.controlChanges = nil
check(!notice.metadataOnlyNotice, "missing control is not neutral")

let mixedDisplay = try planDetail(">f.st.... folder/._existing\n>f.st.... photo.jpg\n*deleting extra.jpg\n")
check(mixedDisplay.blockingLines(nasCompatibility: true) == [">f.st.... photo.jpg", "*deleting extra.jpg"], "error list excludes only classified NAS advisories")
check(mixedDisplay.blockingLines(nasCompatibility: false).count == 3, "strict mode error list retains metadata")
let capped = try planDetail((0..<250).map { ">f.st.... photo\($0).jpg\n" }.joined())
check(capped.total == 250 && capped.blockingLines(nasCompatibility: true).count == 200, "error list bounded without changing total")

// Read-only AppleDouble inspection fixtures.
let meta = work.appendingPathComponent("metadata-fixtures")
try fm.createDirectory(at: meta, withIntermediateDirectories: true)
func be32(_ v: UInt32) -> [UInt8] { [UInt8(truncatingIfNeeded: v >> 24),UInt8(truncatingIfNeeded: v >> 16),UInt8(truncatingIfNeeded: v >> 8),UInt8(truncatingIfNeeded: v)] }
func appleDouble(_ entries: [(UInt32,UInt32,UInt32)], payload: [UInt8] = []) -> Data {
    var a = be32(0x00051607) + be32(0x00020000) + [UInt8](repeating: 0,count: 16) + [UInt8(entries.count >> 8),UInt8(entries.count & 255)]
    for (id,offset,len) in entries { a += be32(id) + be32(offset) + be32(len) }
    a += payload; return Data(a)
}
let validMeta = appleDouble([(2,50,2),(9,52,1)],payload:[1,2,3])
let corruptMeta = appleDouble([(2,38,100)],payload:[0])
try put(meta,"photo.jpg")
try validMeta.write(to: meta.appendingPathComponent("._photo.jpg"))
try Data().write(to: meta.appendingPathComponent("._orphan"))
try corruptMeta.write(to: meta.appendingPathComponent("._invalid"))
try Data([1,2,3,4]).write(to: meta.appendingPathComponent("._unknown"))
try appleDouble([]).write(to: meta.appendingPathComponent("._emptyEntries"))
try put(meta,".DS_Store","finder")
try put(meta,".Spotlight-V100/._ignored","x")
try fm.createSymbolicLink(atPath: meta.appendingPathComponent("._link").path,withDestinationPath: "._photo.jpg")
check(AppleDoubleHeader.parse(validMeta, size: UInt64(validMeta.count)).kind == .recognized, "direct valid AppleDouble header")
check(AppleDoubleHeader.parse(corruptMeta, size: UInt64(corruptMeta.count)).kind == .malformed, "direct invalid AppleDouble header")
check(AppleDoubleHeader.parse(Data(), size: 0).kind == .emptyFile, "direct empty AppleDouble header")
let original = try Data(contentsOf: meta.appendingPathComponent("._photo.jpg"))
let m = scanMetadata(root:meta.path)
check(m.count == 5 && m.paired == 1 && m.orphan == 4 && m.uncertain == 0,"metadata matching and possible orphan detection")
check(m.recognized == 1 && m.resourceForks == 1 && m.finderInfo == 1 && m.emptyFiles == 1 && m.emptyEntries == 1 && m.malformed == 1 && m.unknown == 1,"metadata header classifications")
check(m.excluded == 1 && m.skippedSymlinks == 1 && m.finderStore == 1 && !m.incomplete,"metadata exclusions and symlink skip")
check(m.bytes == UInt64(validMeta.count + corruptMeta.count + 4 + 26),"logical sidecar bytes")
let afterMeta = try Data(contentsOf: meta.appendingPathComponent("._photo.jpg"))
check(original == afterMeta && fm.fileExists(atPath:meta.appendingPathComponent("._orphan").path),"read-only scan leaves files unchanged")
check(scanMetadata(root:meta.path,cancelled:{true}).cancelled,"metadata scan cancellation")
check(scanMetadata(root:meta.appendingPathComponent("missing").path).incomplete,"unavailable metadata root reported")
check(AppleDoubleHeader.parse(Data(validMeta.prefix(26)),size:UInt64(validMeta.count)).kind == .malformed,"truncated descriptor table rejected")

// 4.2.4: narrowly scoped custom-icon sidecar deletion, not a fast-pass candidate.
let iconDeletion = try planDetail(#"*deleting Bilder/._Icon\#015"# + "\n")
check(iconDeletion.total == 1 && iconDeletion.metadata == 1 && iconDeletion.strictExistingMetadata == 0, "exact custom icon sidecar deletion is advisory")
check(iconDeletion.blockingLines(nasCompatibility: true).isEmpty && iconDeletion.blockingLines(nasCompatibility: false).count == 1, "icon advisory only in NAS mode")
check(!iconDeletion.canDeferMetadata(estimatedFiles: 1), "icon deletion never permits fast pass")
for path in ["._Icon", #"._Icon\#015.jpg"#, #"Icon\#015"#, #"._Icon\#015/"#, "._photo.jpg"] {
    let result = try planDetail("*deleting Bilder/" + path + "\n")
    check(result.metadata == 0 && result.blockingLines(nasCompatibility: true).count == 1, "other deletions remain blocking: \(path)")
}
var iconAudit = FileAudit(controlChanges: 1)
iconAudit.controlMetadata = 1; iconAudit.nasCompatibility = true
check(iconAudit.metadataOnlyNotice && !iconAudit.matches, "icon-only advisory is neutral, not full success")
iconAudit.extra = 1
check(!iconAudit.metadataOnlyNotice && !iconAudit.matches, "inventory mismatch still fails")

// Independent periodic deadline, not the event debounce timer.
let clockStart = Date(timeIntervalSince1970: 100000)
let intervalDeadline = IntervalClock.deadline(after: clockStart, interval: 7200)
check(IntervalClock.countdown(deadline: intervalDeadline, now: clockStart) == "02:00:00", "two-hour interval starts at two hours")
check(IntervalClock.countdown(deadline: intervalDeadline, now: clockStart.addingTimeInterval(672)) == "01:48:48", "countdown matches reported screenshot")
check(IntervalClock.countdown(deadline: intervalDeadline, now: clockStart.addingTimeInterval(9000)) == "00:00:00", "overdue deadline after wake clamps to zero")
check(IntervalClock.countdown(deadline: IntervalClock.deadline(after: clockStart, interval: 300), now: clockStart) == "00:05:00", "saved interval change takes effect")
check(IntervalClock.deadline(after: clockStart.addingTimeInterval(100), interval: 7200) == intervalDeadline.addingTimeInterval(100), "successful run resets periodic deadline")
