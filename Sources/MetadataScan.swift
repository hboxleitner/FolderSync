import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

// Read only: bounded header inspection, never loads resource-fork payloads.
struct AppleDoubleHeader {
    enum Kind { case emptyFile, emptyEntries, recognized, malformed, unknown, unreadable }
    var kind: Kind
    var resourceFork = false
    var finderInfo = false
    var other = false
    static func parse(_ data: Data, size: UInt64) -> Self {
        if size == 0 { return .init(kind: .emptyFile) }
        let bytes = [UInt8](data)
        func u32(_ i: Int) -> UInt64 { (0..<4).reduce(0) { ($0 << 8) | UInt64(bytes[i+$1]) } }
        guard bytes.count >= 4 else { return .init(kind: .malformed) }
        guard u32(0) == 0x00051607 else { return .init(kind: .unknown) }
        guard bytes.count >= 26 else { return .init(kind: .malformed) }
        guard [0x00010000,0x00020000].contains(u32(4)) else { return .init(kind: .unknown) }
        let count = Int(bytes[24])*256 + Int(bytes[25]), end = 26 + count*12
        guard end <= bytes.count, UInt64(end) <= size else { return .init(kind: .malformed) }
        var result = Self(kind: .emptyEntries)
        for i in 0..<count {
            let p = 26+i*12, id = u32(p), offset = u32(p+4), length = u32(p+8)
            guard length == 0 || (offset >= UInt64(end) && offset <= size && length <= size-offset) else { return .init(kind: .malformed) }
            if length > 0 {
                result.kind = .recognized
                if id == 2 { result.resourceFork = true } else if id == 9 { result.finderInfo = true } else { result.other = true }
            }
        }
        return result
    }
    static func read(_ path: String, expectedDevice: UInt64) -> (Self, UInt64) {
        let fd = path.withCString { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) }
        guard fd >= 0 else { return (.init(kind: .unreadable),0) }
        defer { _ = close(fd) }
        var st = stat()
        guard fstat(fd,&st) == 0, (st.st_mode & S_IFMT) == S_IFREG, UInt64(truncatingIfNeeded: st.st_dev) == expectedDevice, st.st_size >= 0 else { return (.init(kind: .unreadable),0) }
        let size = UInt64(st.st_size)
        let maxHeader = 26 + 65535*12
        var data = Data(); var buffer = [UInt8](repeating: 0,count: 4096)
        var needed = Int(min(size,26))
        while data.count < needed {
            let amount = min(buffer.count,needed-data.count)
            let n = buffer.withUnsafeMutableBytes { p in
                #if canImport(Darwin)
                Darwin.read(fd,p.baseAddress,amount)
                #else
                Glibc.read(fd,p.baseAddress,amount)
                #endif
            }
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { return (.init(kind: .unreadable),size) }
            data.append(contentsOf: buffer.prefix(n))
            if data.count == 26 {
                let a = [UInt8](data)
                if a.prefix(4).elementsEqual([0,5,22,7]) {
                    needed = Int(min(size,UInt64(min(maxHeader,26+(Int(a[24])*256+Int(a[25]))*12))))
                }
            }
        }
        return (parse(data,size:size),size)
    }
}
struct MetadataReport {
    var count = 0, bytes: UInt64 = 0, paired = 0, orphan = 0, uncertain = 0
    var emptyFiles = 0, emptyEntries = 0, recognized = 0, malformed = 0, unknown = 0, unreadable = 0
    var resourceForks = 0, finderInfo = 0, other = 0, finderStore = 0
    var skippedMounts = 0, skippedSymlinks = 0, errors = 0, excluded = 0
    var candidates: [String] = [], diagnostics: [String] = []
    var cancelled = false
    var incomplete: Bool { cancelled || errors > 0 || unreadable > 0 }
    mutating func note(_ text: String) { errors += 1; if diagnostics.count < 100 { diagnostics.append(text) } }
}
// Foundation's macOS directory enumeration can omit AppleDouble entries.
// Read the actual directory entries for the separate metadata analysis only.
// Fail rather than silently dropping invalid UTF-8 names or readdir errors.
private func metadataDirectoryNames(_ path: String, device: UInt64) throws -> [String] {
    func posixError(_ code: Int32) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: path])
    }
    let fd = path.withCString { open($0, O_RDONLY | O_DIRECTORY | O_NOFOLLOW) }
    guard fd >= 0 else { throw posixError(errno) }
    var st = stat()
    if fstat(fd, &st) != 0 { let code = errno; _ = close(fd); throw posixError(code) }
    guard (st.st_mode & S_IFMT) == S_IFDIR, UInt64(truncatingIfNeeded: st.st_dev) == device else {
        _ = close(fd); throw posixError(EXDEV)
    }
    guard let dir = fdopendir(fd) else { let code = errno; _ = close(fd); throw posixError(code) }
    defer { _ = closedir(dir) } // fdopendir owns fd on success.
    var names = [String]()
    while true {
        errno = 0
        guard let entry = readdir(dir) else {
            let code = errno
            if code != 0 { throw posixError(code) }
            return names
        }
        var nameBuffer = entry.pointee.d_name
        guard let name = withUnsafeBytes(of: &nameBuffer, { raw in
            String(bytes: raw.prefix(while: { $0 != 0 }), encoding: .utf8)
        }) else { throw posixError(EILSEQ) }
        if name != "." && name != ".." { names.append(name) }
    }
}
func scanMetadata(root: String, cancelled: () -> Bool = { false }) -> MetadataReport {
    var result = MetadataReport()
    let fm = FileManager.default
    func info(_ path: String) throws -> [FileAttributeKey: Any] { try fm.attributesOfItem(atPath: path) }
    do {
        let a = try info(root)
        guard a[.type] as? FileAttributeType == .typeDirectory, let device = (a[.systemNumber] as? NSNumber)?.uint64Value else { result.note(root); return result }
        var pending: [(String,String)] = [(root,"")]
        while let (folder,relative) = pending.popLast() {
            if cancelled() { result.cancelled = true; break }
            do {
                let attrs = try info(folder)
                guard attrs[.type] as? FileAttributeType == .typeDirectory, (attrs[.systemNumber] as? NSNumber)?.uint64Value == device else { result.note(folder); continue }
                let names = try metadataDirectoryNames(folder, device: device)
                let exact = Set(names.map { Data($0.utf8) })
                for name in names {
                    if cancelled() { result.cancelled = true; return result }
                    if relative.isEmpty && excludedNames.contains(name) { result.excluded += 1; continue }
                    let path = folder + "/" + name, rel = relative.isEmpty ? name : relative + "/" + name
                    do {
                        let entry = try info(path), type = entry[.type] as? FileAttributeType
                        if type == .typeSymbolicLink { result.skippedSymlinks += 1; continue }
                        if type == .typeDirectory {
                            if (entry[.systemNumber] as? NSNumber)?.uint64Value == device { pending.append((path,rel)) } else { result.skippedMounts += 1 }
                            continue
                        }
                        guard type == .typeRegular else { continue }
                        if name == ".DS_Store" { result.finderStore += 1 }
                        guard name.hasPrefix("._"), name.utf8.count > 2 else { continue }
                        result.count += 1
                        let counterpart = String(name.dropFirst(2))
                        // A non-exact alias on a case/normalization-insensitive volume is uncertain, not orphaned.
                        if exact.contains(Data(counterpart.utf8)) { result.paired += 1 }
                        else if counterpart == "." || counterpart == ".." { result.uncertain += 1 }
                        else {
                            do { _ = try info(folder + "/" + counterpart); result.uncertain += 1 }
                            catch { let e = error as NSError
                                if (e.domain == NSCocoaErrorDomain && e.code == NSFileNoSuchFileError) || (e.domain == NSCocoaErrorDomain && e.code == NSFileReadNoSuchFileError) || (e.domain == NSPOSIXErrorDomain && e.code == Int(ENOENT)) {
                                    result.orphan += 1; if result.candidates.count < 100 { result.candidates.append(rel) }
                                } else { result.uncertain += 1 }
                            }
                        }
                        let (header,size) = AppleDoubleHeader.read(path,expectedDevice:device)
                        result.bytes += size
                        switch header.kind {
                        case .emptyFile: result.emptyFiles += 1
                        case .emptyEntries: result.emptyEntries += 1
                        case .recognized: result.recognized += 1
                        case .malformed: result.malformed += 1
                        case .unknown: result.unknown += 1
                        case .unreadable: result.unreadable += 1; if result.diagnostics.count < 100 { result.diagnostics.append(rel) }
                        }
                        if header.resourceFork { result.resourceForks += 1 }; if header.finderInfo { result.finderInfo += 1 }; if header.other { result.other += 1 }
                    } catch { result.note(rel + ": " + error.localizedDescription) }
                }
            } catch { result.note(relative + ": " + error.localizedDescription) }
        }
    } catch { result.note(error.localizedDescription) }
    return result
}
