import AppKit
import SwiftUI
import Foundation
import CoreServices
import ServiceManagement
import Darwin

struct SettingsHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
struct SettingsView: View {
    @ObservedObject var model: App
    private let accent = Color(red: 0.02, green: 0.48, blue: 0.95)
    private func volumeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    private func dateText(_ date: Date?) -> String {
        guard let date = date else { return "–" }
        return DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .medium)
    }
    private var transferPanel: some View {
        let meter = model.transfer
        let phase = model.checking ? "Vollständigkeit überprüfen" : (model.cancelled ? "Abbruch läuft …" : (model.transferDryRun ? "Testlauf …" : meter.phase))
        let fraction = !model.checking && !model.planning && !model.cancelled ? meter.fraction : nil
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(L(phase), systemImage: model.checking ? "checkmark.shield" : (phase == "Überflüssige Dateien löschen" ? "trash" : "arrow.triangle.2.circlepath"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.green)
                Spacer()
                Text(model.elapsedText).monospacedDigit().foregroundStyle(.secondary).font(.caption)
            }
            if let fraction = fraction {
                HStack {
                    Text(L("Gesamtfortschritt (ca.)")).font(.caption)
                    Spacer()
                    Text("\(Int(fraction * 100)) %").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                ProgressView(value: fraction).tint(.green).transaction { $0.animation = nil }
            } else {
                Text(L(model.checking ? "Übertragung beendet – Prüfung läuft" : (model.planning ? "Übertragungsumfang wird ermittelt …" : (model.transferDryRun ? "Keine Dateien werden verändert" : "Gesamtumfang derzeit nicht bestimmbar"))))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !model.planning && !model.transferDryRun && meter.sawTransfer {
                HStack {
                    Text("\(meter.completedFiles)" + (meter.invalid ? "" : (meter.plan.map { " / \($0.files)" } ?? "")) + " " + L("Dateien"))
                    Spacer()
                    Text(volumeText(meter.bytes) + (meter.invalid ? "" : (meter.plan.map { " / " + volumeText($0.bytes) } ?? "")))
                }.font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                if !model.checking {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("Aktuelle Datei")).font(.caption2).foregroundStyle(.secondary)
                        Text(meter.currentFile.isEmpty ? "–" : meter.currentFile).font(.caption).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                        HStack {
                            Text(L("Übertragungsrate (ca.)")); Spacer()
                            Text(meter.rate.map { volumeText(Int64($0)) + "/s" } ?? "–").monospacedDigit()
                        }.font(.caption2).foregroundStyle(.secondary)
                    }.padding(7).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 7))
                }
            }
            if model.process != nil {
                HStack {
                    Spacer()
                    Button { model.cancelSync() } label: {
                        Label(L("Synchronisierung abbrechen"), systemImage: "stop.circle").fontWeight(.semibold).padding(.horizontal, 6)
                    }.buttonStyle(.borderedProminent).tint(Color(red: 0.68, green: 0.29, blue: 0.23)).disabled(model.cancelled)
                    Spacer()
                }
            }
        }.transaction { $0.animation = nil }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text("FolderSync").font(.system(size: 28, weight: .bold))
                    Text(L("Einweg-Synchronisierung für Ordner")).foregroundStyle(.secondary).font(.subheadline)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Picker(L("Sprache"), selection: $model.uiLanguage) {
                        Text(L("Sprache")).tag("system")
                        Text("Deutsch").tag("de")
                        Text("English").tag("en")
                    }.labelsHidden().frame(width: 125).help(L("Sprache"))
                    Button { model.showAbout() } label: { Label(L("Über"), systemImage: "info.circle") }.font(.caption)
                }
            }
            panel {
                endpoint(L("Quelle"), path: model.draftSource, source: true)
                Divider()
                endpoint(L("Ziel"), path: model.draftTarget, source: false)
            }
            panel {
                Text(L("Synchronisierung")).font(.headline)
                Toggle(isOn: $model.draftAuto) { Label(L("Automatisch synchronisieren"), systemImage: "arrow.triangle.2.circlepath") }.toggleStyle(.switch)
                Toggle(isOn: $model.draftEfficient) { Label(L("Energiesparmodus (flexible Timer)"), systemImage: "leaf") }.toggleStyle(.switch).disabled(model.busy)
                Divider()
                HStack { Label(L("Intervall"), systemImage: "clock"); Spacer(); Picker("", selection: $model.draftInterval) { Text(L("30 Sekunden")).tag(30); Text(L("60 Sekunden")).tag(60); Text(L("5 Minuten")).tag(300); Text(L("15 Minuten")).tag(900); Text(L("1 Stunde")).tag(3600); Text(L("2 Stunden")).tag(7200); Text(L("8 Stunden")).tag(28800) }.labelsHidden().frame(width: 145).disabled(model.busy) }
                Divider()
                Toggle(isOn: $model.draftLogin) { Label(L("Beim Anmelden starten"), systemImage: "power") }.toggleStyle(.switch)
                Divider()
                HStack { Label(L("Status"), systemImage: "waveform.path"); Spacer(); Circle().fill(model.statusColor).frame(width: 8, height: 8); Text(L(model.displayStatus)).font(.caption).lineLimit(2) }
                VStack(alignment: .leading, spacing: 3) {
                    HStack { Text(L("Letzte Synchronisierung")); Spacer(); Text(dateText(model.displayForPair?.lastTransfer)) }
                    HStack { Text(L("Letzte bestätigte Bestandsprüfung")); Spacer(); Text(dateText(model.displayForPair?.lastInventory)) }
                    if model.fastModeActive {
                        HStack { Text(L("Nächster Vollsync")); Spacer(); Text(model.fullSyncDue.map { $0 > Date() ? dateText($0) : L("Beim nächsten Lauf") } ?? L("Beim nächsten Lauf")) }
                        if let bytes = model.displayForPair?.deferredBytes {
                            HStack { Text(L("Zurückgestelltes Volumen (ca.)")); Spacer(); Text(volumeText(bytes)).foregroundStyle(.secondary) }
                        }
                    }
                }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
                HStack { Label(L("Nächste Intervallprüfung"), systemImage: "timer"); Spacer(); Text(L(model.countdown)).monospacedDigit() }.font(.caption)
                if let a = model.auditResult {
                    Divider()
                    HStack {
                        VStack { Text(L("Quelle")).foregroundStyle(Color.blue); Text("\(a.source)").font(.title2.bold()).monospacedDigit(); Text("\(a.source - a.sourceMetadata) " + L("Nutzdateien") + " · \(a.sourceMetadata) " + L("Metadaten")).font(.caption2).foregroundStyle(.secondary) }
                        Spacer()
                        VStack { Text(L("Ziel")).foregroundStyle(Color(red: 0.79, green: 0.49, blue: 0.08)); Text("\(a.target)").font(.title2.bold()).monospacedDigit(); Text("\(a.target - a.targetMetadata) " + L("Nutzdateien") + " · \(a.targetMetadata) " + L("Metadaten")).font(.caption2).foregroundStyle(.secondary) }
                    }
                    let verified = a.inventoryMatches
                    Label(verified ? L("Dateipfade und Größen stimmen überein") : L("Prüfung nicht bestätigt – siehe Protokoll"), systemImage: verified ? "checkmark.shield" : "exclamationmark.triangle").font(.caption).foregroundStyle(verified ? Color.green : Color.orange)
                    if a.error != nil || a.controlError != nil {
                        Text(L("Zählung oder Kontrolllauf unvollständig")).font(.caption2).foregroundStyle(Color.orange)
                    }
                    if model.metadataNotice {
                        Label(L("Keine blockierenden rsync-Abweichungen erkannt"), systemImage: "checkmark.circle").font(.caption).foregroundStyle(Color.green)
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Image(systemName: "info.circle")
                            Text(a.metadataDeferred ? L("Metadateneinträge zurückgestellt: ") + String(model.displayForPair?.deferredEntries ?? a.controlMetadata) : L("Metadatenabweichungen: ") + String(a.advisoryChanges))
                            Spacer(minLength: 4)
                            Button(L("Details")) { model.openLog() }.buttonStyle(.link)
                        }.font(.caption).foregroundStyle(.secondary)
                        .help(L("Metadaten sind nicht vollständig abgeglichen. Details im Protokoll."))
                    } else {
                        if a.metadataDeferred { Text(L("Metadatenübertragung zurückgestellt – kein Schreibzugriff")).font(.caption).foregroundStyle(Color.orange) }
                        if let total = a.controlChanges {
                            Text(L("rsync-Kontrolllauf") + ": \(total) " + L("Abweichungen")).font(.caption).foregroundStyle(total == 0 && a.controlError == nil ? Color.green : Color.orange)
                            if total > 0 {
                                Text("AppleDouble: \(a.controlMetadata) · Finder: \(a.controlFinder) · " + L("Ordnerzeiten") + ": \(a.controlDirectoryTimes) · " + L("Weitere") + ": \(total - a.advisoryChanges)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if !verified {
                        Text(L("Fehlend: ") + String(a.missing) + L(" · Zusätzlich: ") + String(a.extra) + L(" · Abweichend: ") + String(a.different)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Spacer()
                    Button { model.apply(run: true) } label: {
                        Label(L("Jetzt synchronisieren"), systemImage: "arrow.triangle.2.circlepath")
                            .fontWeight(.semibold)
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .disabled(model.busy)
                    Spacer()
                }
                if model.busy {
                    Divider()
                    transferPanel
                }

            }
            panel {
                Text(L("Sicherheit")).font(.headline)
                Label(L("Nur Quelle → Ziel spiegeln"), systemImage: "shield.checkered")
                Toggle(isOn: $model.draftDeleteFirst) { Label(L("Überflüssige Zieldateien zuerst löschen"), systemImage: "trash") }.toggleStyle(.switch).disabled(model.busy).help(L("Spart Platz vor dem Kopieren. Bei Abbruch können bereits Dateien gelöscht sein."))
                Toggle(isOn: $model.draftVerifyRsync) { Label(L("Zusätzlicher rsync-Kontrolllauf"), systemImage: "checkmark.shield") }.toggleStyle(.switch).disabled(model.busy).help(L("Rein lesender Kontrolllauf nach der Übertragung. Kann länger dauern."))
                Toggle(isOn: $model.draftNasCompatibility) { Label(L("NAS-Kompatibilitätsmodus"), systemImage: "externaldrive") }.toggleStyle(.switch).disabled(model.busy).help(L("Metadatenwarnungen bei NAS getrennt bewerten; keine Dateien ausschließen."))
                if model.draftNasCompatibility {
                    Toggle(isOn: $model.draftMetadataFast) { Label(L("Metadaten-Schnelllauf"), systemImage: "bolt.shield") }.toggleStyle(.switch).disabled(model.busy || !model.draftVerifyRsync || model.draftChecksum).help(L("Nur bei ausschließlich bekannten AppleDouble-Abweichungen: Übertragung bis zum nächsten Vollsync zurückstellen. Metadaten können veraltet bleiben. Kontrolllauf erforderlich."))
                    if model.draftMetadataFast { Label(L("Metadaten können bis zum Vollsync veraltet bleiben."), systemImage: "info.circle").font(.caption2).foregroundStyle(.secondary).help(L("Metadaten können bis zum Vollsync veraltet bleiben. Nach Neustart oder spätestens nach 24 Stunden beim nächsten Lauf wird vollständig synchronisiert.")) }
                }
                Toggle(isOn: $model.draftChecksum) { Label(L("Dateiinhalte per Prüfsumme vergleichen"), systemImage: "checkmark.shield") }.toggleStyle(.switch).disabled(model.busy)
                Toggle(isOn: $model.draftAwake) { Label(L("Ruhezustand während Sync verhindern"), systemImage: "moon.zzz") }.toggleStyle(.switch).disabled(model.busy)
                Label(L("Löschungen werden auch im Ziel übernommen."), systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Color.orange).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                Button { model.exportConfig() } label: { Label("Export", systemImage: "square.and.arrow.up") }
                Button { model.importConfig() } label: { Label("Import", systemImage: "square.and.arrow.down") }.disabled(model.busy)
                Spacer()
                Button { model.openLog() } label: { Label(L("Protokolle"), systemImage: "clock.arrow.circlepath") }
            }.font(.caption)
            HStack {
                Spacer()
                Button { model.apply(run: true) } label: { Label(L("Speichern & synchronisieren"), systemImage: "arrow.triangle.2.circlepath").fontWeight(.semibold) }.buttonStyle(.borderedProminent).tint(model.hasChanges ? accent : Color.gray)
                Spacer()
            }.frame(maxWidth: .infinity).controlSize(.regular).disabled(model.busy)
        }.padding(18).padding(.top, 12).frame(width: 580).fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { proxy in Color.clear.preference(key: SettingsHeight.self, value: proxy.size.height) })
        .onPreferenceChange(SettingsHeight.self) { height in
            DispatchQueue.main.async { if let w = model.window, height > 0, abs(w.contentRect(forFrameRect: w.frame).height - height) > 1 { let top = w.frame.maxY; w.setContentSize(NSSize(width: 580, height: height)); w.setFrameTopLeftPoint(NSPoint(x: w.frame.minX, y: top)) } }
        }
        .onAppear { model.windowClock(true) }.onDisappear { model.windowClock(false) }
        .background {
            ZStack { Rectangle().fill(.regularMaterial); LinearGradient(colors: [Color.blue.opacity(0.10), Color.orange.opacity(0.10), Color.clear], startPoint: .topTrailing, endPoint: .bottomLeading) }
        }.tint(accent)
    }
    func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6, content: content).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.28)))
    }
    func endpoint(_ title: String, path: String, source: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill").font(.system(size: 27)).foregroundStyle((source ? Color.blue : Color(red: 0.96, green: 0.65, blue: 0.19)).gradient)
            VStack(alignment: .leading, spacing: 3) { Text(title).fontWeight(.semibold); Text(path.isEmpty ? L("Nicht ausgewählt") : path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(path) }
            Spacer()
            Button { model.openEndpoint(path) } label: { Image(systemName: "folder") }.help(L("Im Finder öffnen")).disabled(path.isEmpty)
            Button(L("Auswählen …")) { model.pick(source) }.disabled(model.busy)
        }
    }
}

struct ActivityView: View {
    @ObservedObject var model: App
    @State private var tab = 0
    @State private var selected: URL? = nil
    var body: some View {
        VStack(spacing: 8) {
            Picker(L("Ansicht"), selection: $tab) {
                Text(L("Verlauf")).tag(0)
                Text(L("Protokolle")).tag(1)
            }.pickerStyle(.segmented).padding(.horizontal, 16).padding(.top, 12)
            if tab == 0 {
                HistoryView(model: model, openEntry: { url in selected = url; tab = 1 })
            } else {
                LogView(model: model, selected: $selected)
            }
        }.background(.regularMaterial)
    }
}
struct LogView: View {
    @ObservedObject var model: App
    @Binding var selected: URL?
    @State private var content = ""
    @State private var copying = false
    @State private var copyMessage = ""
    @State private var offset: UInt64 = 0
    @State private var length: UInt64 = 0
    private let page: UInt64 = 256 * 1024
    func load(_ start: UInt64? = nil) {
        guard let url = selected, let h = try? FileHandle(forReadingFrom: url) else { content = L("Kein Protokoll verfügbar."); offset = 0; length = 0; return }
        defer { try? h.close() }
        do {
            length = try h.seekToEnd(); offset = min(start ?? (length > page ? length - page : 0), length)
            try h.seek(toOffset: offset)
            content = String(decoding: try h.read(upToCount: Int(page)) ?? Data(), as: UTF8.self)
        } catch { content = error.localizedDescription }
    }
    func copyLog() {
        guard let url = selected, !copying else { return }
        copying = true; copyMessage = ""
        DispatchQueue.global(qos: .utility).async {
            let result = Result { String(decoding: try Data(contentsOf: url), as: UTF8.self) }
            DispatchQueue.main.async {
                copying = false
                switch result {
                case .success(let text):
                    let board = NSPasteboard.general
                    board.clearContents()
                    copyMessage = board.setString(text, forType: .string) ? L("Protokoll kopiert") : L("Kopieren fehlgeschlagen")
                case .failure(let error):
                    copyMessage = L("Kopieren fehlgeschlagen") + ": " + error.localizedDescription
                }
            }
        }
    }
    func title(_ url: URL) -> String {
        let name = url.lastPathComponent
        if name.contains("Altbestand") { return L("Altbestand – ") + name }
        if let stamp = Double(name.split(separator: "-")[1]) { return DateFormatter.localizedString(from: Date(timeIntervalSince1970: stamp), dateStyle: .medium, timeStyle: .medium) }
        return name
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Synchronisierungsprotokolle")).font(.title2.bold())
            HStack {
                Picker(L("Protokoll"), selection: $selected) {
                    Text(L("Auswählen …")).tag(nil as URL?)
                    ForEach(model.logFiles, id: \.self) { url in Text(title(url)).tag(Optional(url)) }
                }
                Button(L("Aktualisieren")) { model.refreshLogs(); if selected == nil || !model.logFiles.contains(selected!) { selected = model.logFiles.first }; load() }
                Button { copyLog() } label: { Label(L("Kopieren"), systemImage: "doc.on.doc") }.disabled(selected == nil || copying)
            }
            if !copyMessage.isEmpty { Text(copyMessage).font(.caption).foregroundStyle(.secondary) }
            ScrollView([.vertical, .horizontal]) { Text(content).font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8) }.background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button(L("Älterer Abschnitt")) { load(offset > page ? offset - page : 0) }.disabled(offset == 0)
                Button(L("Neuerer Abschnitt")) { load(min(offset + page, length)) }.disabled(offset + page >= length)
                Spacer(); Text("\(model.logFiles.count) / 10 · Byte \(offset) \(L("von")) \(length)").font(.caption)
            }
        }.padding(16).onAppear { model.refreshLogs(); if selected == nil || !model.logFiles.contains(selected!) { selected = model.logFiles.first }; load() }.onChange(of: selected) { _ in load() }
    }
}
struct HistoryView: View {
    @ObservedObject var model: App
    var openEntry: (URL) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Synchronisierungsverlauf")).font(.title2.bold())
            Text(L("Letzte 500 abgeschlossene Läufe · lokal gespeichert")).font(.caption).foregroundStyle(.secondary)
            if model.history.isEmpty { Text(L("Noch keine abgeschlossenen Läufe.")).foregroundStyle(.secondary); Spacer() }
            else { List(model.history) { e in
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Image(systemName: e.symbol).foregroundStyle(e.result == "Metadaten-Schnelllauf" ? Color.secondary : (e.severity == "success" ? Color.green : (e.severity == "warning" ? Color.orange : (e.severity == "neutral" ? Color.gray : Color.red)))); Text(L(e.presentation)).fontWeight(.semibold); Spacer(); Text(e.date, style: .date); Text(e.date, style: .time) }.font(.subheadline)
                    Text(e.source + " → " + e.target).font(.caption).lineLimit(2)
                    Text("\(e.dry ? L("Testlauf") : L("Spiegelung")) · \(e.checksum ? L("Prüfsumme") : L("Zeit/Größe")) · \(Int(e.duration)) s").font(.caption2).foregroundStyle(.secondary)
                    if let bytes = e.deferredBytes {
                        Text(L("Zurückgestelltes Volumen (ca.)") + ": " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) + (e.deferredEntries.map { " · \($0) " + L("Metadateneinträge") } ?? "")).font(.caption2).foregroundStyle(.secondary)
                    }
                    if let name = e.logName, let url = model.logFiles.first(where: { $0.lastPathComponent == name }) {
                        Button(L("Protokoll anzeigen")) { openEntry(url) }.font(.caption)
                    } else { Text(L("Kein verknüpftes Protokoll verfügbar")).font(.caption2).foregroundStyle(.secondary) }
                }.padding(.vertical, 5)
            } }

        }.padding(20).background(.regularMaterial)
    }
}
