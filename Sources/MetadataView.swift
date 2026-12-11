import AppKit
import SwiftUI
import Foundation
import Darwin

private final class MetadataCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
}
private struct MetadataSide {
    let filesystem: String
    let report: MetadataReport
    static func read(_ endpoint: Endpoint, token: MetadataCancellation) -> Self {
        var info = statfs()
        guard !token.cancelled, endpoint.valid(), endpoint.path.withCString({ foldersync_mount_info($0, &info) }) == 0 else {
            var r = MetadataReport(); r.errors = 1; r.cancelled = token.cancelled
            return .init(filesystem: "", report: r)
        }
        let fs = withUnsafeBytes(of: info.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        var r = scanMetadata(root: endpoint.path, cancelled: { token.cancelled })
        if !token.cancelled && !endpoint.valid() { r.errors += 1 }
        if token.cancelled { r.cancelled = true }
        return .init(filesystem: fs, report: r)
    }
}
struct MetadataAnalysisView: View {
    @ObservedObject var model: App
    let settings: Settings
    let close: () -> Void
    @State private var token: MetadataCancellation?
    @State private var source: MetadataSide?
    @State private var target: MetadataSide?
    @State private var tab = 0
    @State private var finished: Date?
    private var running: Bool { token != nil }
    private func start() {
        guard !running, !model.busy else { return }
        source = nil; target = nil; finished = nil
        let t = MetadataCancellation(), s = settings
        token = t
        DispatchQueue.global(qos: .utility).async {
            let a = MetadataSide.read(s.source, token: t)
            let b = MetadataSide.read(s.target, token: t)
            DispatchQueue.main.async {
                guard token === t else { return }
                source = a; target = b; finished = Date(); token = nil
            }
        }
    }
    private func stop() { token?.cancel() }
    private func fsName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "exfat": return "exFAT"
        case "apfs": return "APFS"
        case "hfs": return "HFS+"
        case "smbfs": return "SMB / NAS"
        case "nfs": return "NFS / NAS"
        case "afpfs": return "AFP / NAS"
        case "msdos": return "FAT"
        case "ntfs": return "NTFS"
        case "": return L("Nicht erkannt")
        default: return raw
        }
    }
    private func advice(_ raw: String) -> String {
        switch raw.lowercased() {
        case "exfat", "msdos", "ntfs": return L("AppleDouble-Dateien können wichtige macOS-Attribute speichern. Nicht pauschal löschen oder zusammenführen.")
        case "apfs", "hfs": return L("Das Dateisystem unterstützt native macOS-Metadaten. Vor einer Bereinigung Begleitdateien trotzdem einzeln prüfen.")
        case "smbfs", "nfs", "afpfs": return L("Die Metadatendarstellung hängt vom Server ab. Das tatsächliche NAS-Dateisystem ist über die Freigabe nicht bestimmbar.")
        default: return L("Keine sichere Bereinigungsempfehlung für dieses Dateisystem.")
        }
    }
    private func line(_ label: String, _ number: Int) -> some View {
        HStack { Text(L(label)); Spacer(); Text(number.formatted()).monospacedDigit() }.font(.subheadline)
    }
    private func report(_ side: MetadataSide) -> some View {
        let r = side.report
        return VStack(alignment: .leading, spacing: 10) {
            HStack { Text(L("Dateisystem")).font(.headline); Spacer(); Text(fsName(side.filesystem)).font(.headline).foregroundStyle(Color.blue) }
            Text(advice(side.filesystem)).font(.caption).foregroundStyle(.secondary)
            if r.incomplete || r.uncertain > 0 {
                Label(L("Analyse unvollständig oder Zuordnung unklar. Keine Löschentscheidung ableiten."), systemImage: "info.circle").font(.caption).foregroundStyle(.orange)
            }
            Divider()
            HStack { Text(L("AppleDouble-Dateien")).font(.headline); Spacer(); Text(r.count.formatted()).font(.title2.bold()).monospacedDigit() }
            HStack { Text(L("Gelesene Dateigrößen")); Spacer(); Text(ByteCountFormatter.string(fromByteCount: Int64(clamping: r.bytes), countStyle: .file)) }.font(.subheadline)
            line("Mit zugehörigem Namen",r.paired)
            line("Möglicherweise verwaist",r.orphan)
            line("Zuordnung unklar",r.uncertain)
            Divider()
            Text(L("Inhalt laut AppleDouble-Kopfzeile")).font(.headline)
            line("Mit nicht leeren Einträgen",r.recognized)
            line("Resource Fork vorhanden",r.resourceForks)
            line("Finder-Informationen vorhanden",r.finderInfo)
            line("Andere Einträge vorhanden",r.other)
            line("Datei mit 0 Bytes",r.emptyFiles)
            line("Keine nicht leeren Einträge",r.emptyEntries)
            line("Ungültige Kopfzeile",r.malformed)
            line("Unbekanntes Format",r.unknown)
            line("Nicht lesbar",r.unreadable)
            Text(L("Einträge können mehrere Typen enthalten. Kopfzeilen sind keine Prüfung des tatsächlichen Metadateninhalts.")).font(.caption).foregroundStyle(.secondary)
            Divider()
            line("Finder-Dateien (.DS_Store)",r.finderStore)
            line("Übersprungene Mounts",r.skippedMounts)
            line("Übersprungene Symlinks",r.skippedSymlinks)
            line("Ausgeschlossene Wurzeleinträge",r.excluded)
            line("Lesefehler",r.errors)
            if !r.candidates.isEmpty {
                Divider()
                Text(L("Mögliche verwaiste Dateien – nur zur Prüfung")).font(.headline)
                Text(L("Kein sicherer Löschkandidat. Namen und Metadaten vor jeder Änderung prüfen.")).font(.caption).foregroundStyle(.secondary)
                ForEach(Array(r.candidates.enumerated()), id: \.offset) { entry in
                    Text(entry.element).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                if r.orphan > r.candidates.count { Text(L("Weitere Einträge nicht angezeigt") + ": \(r.orphan-r.candidates.count)").font(.caption).foregroundStyle(.secondary) }
            }
            if !r.diagnostics.isEmpty {
                Divider(); Text(L("Lesediagnosen (Auszug)")).font(.headline)
                ForEach(Array(r.diagnostics.enumerated()), id: \.offset) { entry in Text(entry.element).font(.caption).textSelection(.enabled) }
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass.circle").font(.system(size: 34)).foregroundStyle(Color.blue)
                VStack(alignment: .leading) { Text(L("Metadatenanalyse")).font(.title2.bold()); Text(L("Rein lesend · keine automatische Bereinigung")).font(.caption).foregroundStyle(.secondary) }
                Spacer()
            }
            Text(L("Momentaufnahme der sichtbaren Begleitdateien. Die Analyse ändert keine Dateiinhalte und prüft nicht die Gleichheit von Quelle und Ziel.")).font(.caption).foregroundStyle(.secondary)
            Picker("",selection: $tab) { Text(L("Quelle")).tag(0); Text(L("Ziel")).tag(1) }.pickerStyle(.segmented).labelsHidden()
            Text(tab == 0 ? settings.source.path : settings.target.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).contrastHelp(tab == 0 ? settings.source.path : settings.target.path)
            if running {
                VStack(spacing: 10) { ProgressView(); Text(L("Metadaten werden gelesen …")).font(.subheadline); Text(L("Bei langsamen Freigaben kann der Abbruch verzögert sein.")).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let side = tab == 0 ? source : target {
                ScrollView { report(side) }.background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
            } else {
                Text(L("Analyse starten, um beide gespeicherten Ordner zu untersuchen.")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let finished = finished { Text(L("Stand der Analyse") + ": " + DateFormatter.localizedString(from: finished,dateStyle: .short,timeStyle: .medium)).font(.caption).foregroundStyle(.secondary) }
            HStack {
                if running { Button(L("Analyse abbrechen")) { stop() } }
                else { Button(L("Analyse starten")) { start() }.disabled(model.busy) }
                Spacer()
                Button(L("Schließen"),action: close).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 560,height: 660)
        .onAppear { start() }
        .onDisappear { stop() }
        .onChange(of: model.busy) { busy in if busy { stop(); source = nil; target = nil; finished = nil } }
    }
}
