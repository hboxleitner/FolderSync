import AppKit
import SwiftUI
import Foundation
import CoreServices
import ServiceManagement
import Darwin

// Local volumes retain UUID + inode checks. Network mounts use the actual
// kernel-reported mount source, type and mount point, never a path alone.
import CryptoKit

private func mountString<T>(_ value: T) -> String {
    withUnsafeBytes(of: value) { bytes in
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
private func fingerprint(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}
struct NetworkIdentity: Codable, Equatable {
    let filesystem: String
    let mountPoint: String
    let shareFingerprint: String
    let overlapFingerprint: String
    let relativePath: String
}
struct Endpoint: Codable {
    let path: String
    let volume: String
    let inode: UInt64
    // Optional for backwards-compatible decoding of 4.1 and earlier settings.
    var network: NetworkIdentity? = nil
    static func read(_ path: String) throws -> Endpoint {
        let u = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        let a = try FileManager.default.attributesOfItem(atPath: u.path)
        guard a[.type] as? FileAttributeType == .typeDirectory else { throw CocoaError(.fileReadUnknown) }
        var info = statfs()
        let mountError = u.path.withCString { foldersync_mount_info($0, &info) }
        guard mountError == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(mountError))
        }
        let fs = mountString(info.f_fstypename)
        let local = (info.f_flags & UInt32(MNT_LOCAL)) != 0
        if ["smbfs", "nfs", "afpfs"].contains(fs) {
            let root = URL(fileURLWithPath: mountString(info.f_mntonname)).standardizedFileURL.path
            let share = mountString(info.f_mntfromname)
            guard !share.isEmpty, root != "/", u.path == root || u.path.hasPrefix(root + "/") else {
                throw NSError(domain: "FolderSync", code: 5, userInfo: [NSLocalizedDescriptionKey: L("Netzwerkfreigabe konnte nicht eindeutig erkannt werden.")])
            }
            // Do not store mount-source strings (which may contain account names).
            // For overlap checks ignore the SMB/AFP user portion, if present.
            var overlapName = share
            if fs != "nfs", share.hasPrefix("//"), let slash = share.dropFirst(2).firstIndex(of: "/") {
                let authority = share[share.index(share.startIndex, offsetBy: 2)..<slash]
                if let at = authority.lastIndex(of: "@") { overlapName = "//" + String(share[share.index(after: at)...]) }
            }
            let relative = u.path == root ? "" : String(u.path.dropFirst(root.count + 1))
            let n = NetworkIdentity(filesystem: fs, mountPoint: root, shareFingerprint: fingerprint(fs + ":" + share), overlapFingerprint: fingerprint(fs + ":" + overlapName.lowercased()), relativePath: relative)
            return Endpoint(path: u.path, volume: "network:" + n.shareFingerprint, inode: (a[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0, network: n)
        }
        guard local else { throw NSError(domain: "FolderSync", code: 6, userInfo: [NSLocalizedDescriptionKey: L("Diese Art von Netzwerkfreigabe wird nicht unterstützt.")]) }
        let v = try u.resourceValues(forKeys: [.volumeUUIDStringKey])
        guard let uuid = v.volumeUUIDString, let inode = (a[.systemFileNumber] as? NSNumber)?.uint64Value else {
            throw NSError(domain: "FolderSync", code: 1, userInfo: [NSLocalizedDescriptionKey: L("Ordner oder Laufwerk ohne stabile UUID nicht unterstützt.")])
        }
        return Endpoint(path: u.path, volume: uuid, inode: inode)
    }
    func valid() -> Bool {
        guard let e = try? Endpoint.read(path), e.path == path else { return false }
        if let n = network { return e.network == n }
        return e.network == nil && e.volume == volume && e.inode == inode
    }
    func conflicts(with other: Endpoint) -> Bool {
        if let n = network, let m = other.network {
            // Catch two mounts of the same share, including overlapping subfolders.
            guard n.overlapFingerprint == m.overlapFingerprint else { return false }
            let a = n.relativePath.lowercased(), b = m.relativePath.lowercased()
            return a.isEmpty || b.isEmpty || a == b || a.hasPrefix(b + "/") || b.hasPrefix(a + "/")
        }
        return network == nil && other.network == nil && volume == other.volume && inode == other.inode
    }
}
struct FileAudit {
    var source = 0; var target = 0; var missing = 0; var extra = 0; var different = 0
    var matches: Bool { missing == 0 && extra == 0 && different == 0 }
}
struct SyncPreview {
    var added = 0; var updated = 0; var deleted = 0; var other = 0
}
let excludedNames: Set<String> = [".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems", ".DocumentRevisions-V100", ".VolumeIcon.icns"]
func walkFiles(_ endpoint: Endpoint, visit: (String, String) throws -> Void) throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: endpoint.path)
    let device = try fm.attributesOfItem(atPath: root.path)[.systemNumber] as? NSNumber
    var failure: Error?
    guard let entries = fm.enumerator(at: root, includingPropertiesForKeys: nil, options: [], errorHandler: { _, error in failure = error; return false }) else { throw CocoaError(.fileReadUnknown) }
    let prefix = root.path + "/"
    for case let url as URL in entries {
        try autoreleasepool {
            let path = String(url.path.dropFirst(prefix.count))
            if excludedNames.contains(String(path.split(separator: "/").first ?? "")) { entries.skipDescendants(); return }
            let a = try fm.attributesOfItem(atPath: url.path)
            if let device = device, let child = a[.systemNumber] as? NSNumber, child != device { entries.skipDescendants(); return }
            if let signature = try fileSignature(url.path, attributes: a) { try visit(path, signature) }
        }
    }
    if let failure = failure { throw failure }
}
func fileSignature(_ path: String, attributes: [FileAttributeKey: Any]) throws -> String? {
    let type = attributes[.type] as? FileAttributeType
    if type == .typeRegular { return "file:" + String((attributes[.size] as? NSNumber)?.uint64Value ?? 0) }
    if type == .typeSymbolicLink { return "link:" + (try FileManager.default.destinationOfSymbolicLink(atPath: path)) }
    return nil
}
func counterpart(_ root: Endpoint, _ relative: String, device: NSNumber?) throws -> String? {
    let fm = FileManager.default
    var path = root.path
    let components = relative.split(separator: "/")
    for (i, component) in components.enumerated() {
        path += "/" + component
        let a: [FileAttributeKey: Any]
        do { a = try fm.attributesOfItem(atPath: path) } catch {
            let e = error as NSError
            if e.domain == NSCocoaErrorDomain && (e.code == NSFileNoSuchFileError || e.code == NSFileReadNoSuchFileError) { return nil }
            if e.domain == NSPOSIXErrorDomain && (e.code == Int(ENOENT) || e.code == Int(ENOTDIR)) { return nil }
            throw error
        }
        if let device = device, let child = a[.systemNumber] as? NSNumber, child != device { return nil }
        if i == components.count - 1 { return try fileSignature(path, attributes: a) }
        if a[.type] as? FileAttributeType != .typeDirectory { return nil }
    }
    return nil
}
func audit(_ s: Settings) throws -> FileAudit {
    var result = FileAudit()
    let sourceDevice = try FileManager.default.attributesOfItem(atPath: s.source.path)[.systemNumber] as? NSNumber
    let targetDevice = try FileManager.default.attributesOfItem(atPath: s.target.path)[.systemNumber] as? NSNumber
    var sourceCache = Set<Data>()
    let cacheLimit = 8192
    try walkFiles(s.source) { path, signature in
        if sourceCache.count < cacheLimit { sourceCache.insert(Data(path.utf8)) }
        result.source += 1
        if let other = try counterpart(s.target, path, device: targetDevice) { if other != signature { result.different += 1 } } else { result.missing += 1 }
    }
    try walkFiles(s.target) { path, _ in
        result.target += 1
        if !sourceCache.contains(Data(path.utf8)) { if try counterpart(s.source, path, device: sourceDevice) == nil { result.extra += 1 } }
    }
    return result
}
struct Settings: Codable { var source: Endpoint; var target: Endpoint; var interval: Double = 60 }

struct HistoryEntry: Codable, Identifiable {
    var id = UUID(); var logName: String? = nil; var date: Date; var duration: Double; var source: String; var target: String; var result: String; var dry: Bool; var checksum: Bool
}
struct PortableConfig: Codable { var version = 1; var source: String; var target: String; var interval: Int; var automatic: Bool; var checksum: Bool; var awake: Bool; var login: Bool; var efficient: Bool? = nil; var deleteFirst: Bool? = nil }

