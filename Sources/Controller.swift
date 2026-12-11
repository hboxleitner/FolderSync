import AppKit
import SwiftUI
import Foundation
import CoreServices
import ServiceManagement
import Darwin

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    var window: NSWindow?
    @Published var uiLanguage = UserDefaults.standard.string(forKey: "uiLanguage") ?? "system" {
        didSet {
            UserDefaults.standard.set(uiLanguage, forKey: "uiLanguage")
            logWindow?.title = L("FolderSync – Protokolle")
            rebuild()
        }
    }
    @objc func showAbout() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "4.2.6"
        let a = NSAlert()
        a.messageText = "FolderSync " + version
        a.informativeText = "macOS Compatibility Edition · macOS\n\n" + L("Dateien automatisch von der Quelle zum Ziel spiegeln. FolderSync läuft lokal in der Menüleiste, unterstützt NAS-Freigaben und prüft den Dateibestand nach der Synchronisierung. Löschungen werden im Ziel übernommen.")
        a.icon = NSApp.applicationIconImage
        a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    @Published var deleteFirst = UserDefaults.standard.object(forKey: "deleteFirstV415") as? Bool ?? true
    @Published var draftDeleteFirst = true
    @Published var verifyRsync = UserDefaults.standard.bool(forKey: "verifyRsync")
    @Published var draftVerifyRsync = false
    @Published var nasCompatibility = UserDefaults.standard.bool(forKey: "nasCompatibility")
    @Published var draftNasCompatibility = false
    @Published var metadataFast = UserDefaults.standard.bool(forKey: "metadataFast")
    @Published var draftMetadataFast = false
    // Session-local: restart or endpoint/option change forces a full transfer.
    @Published private var lastFullMetadataSync: Date?
    private var lastFullMetadataKey: Data?
    @Published private var runDisplay: RunDisplay?
    private func endpointKey(_ s: Settings) -> Data? {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(Settings(source: s.source, target: s.target, interval: 0))
    }
    var displayForPair: RunDisplay? {
        guard let s = settings, let key = endpointKey(s), runDisplay?.endpointKey == key,
              draftSource == s.source.path, draftTarget == s.target.path else { return nil }
        return runDisplay
    }
    var fullSyncDue: Date? {
        guard let s = settings, let key = endpointKey(s), lastFullMetadataKey == key,
              draftSource == s.source.path, draftTarget == s.target.path else { return nil }
        return lastFullMetadataSync?.addingTimeInterval(86400)
    }
    var fastModeActive: Bool {
        guard let s = settings else { return false }
        return metadataFast && verifyRsync && nasCompatibility && !checksum && (s.source.network != nil || s.target.network != nil)
    }
    private func saveRunDisplay(_ value: RunDisplay) {
        runDisplay = value
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: "runDisplay420") }
    }
    @Published var draftChecksum = false
    @Published var draftAwake = true
    @Published var draftEfficient = true
    @Published var draftLogin = false
    var hasChanges: Bool {
        guard let s = settings else { return true }
        return draftMetadataFast != metadataFast || draftNasCompatibility != nasCompatibility || draftVerifyRsync != verifyRsync || draftDeleteFirst != deleteFirst || draftSource != s.source.path || draftTarget != s.target.path || draftInterval != Int(s.interval) || draftAuto != !paused || draftChecksum != checksum || draftAwake != awake || draftEfficient != efficient || draftLogin != (SMAppService.mainApp.status == .enabled)
    }
    var burstStart: Date?
    var changedPaths = Set<String>()
    var stabilitySnapshot: [String: String] = [:]
    var stabilityOverflow = false
    var reconnectTimer: Timer?
    var reconnectDelay: TimeInterval = 5
    var workspaceObservers: [NSObjectProtocol] = []
    func clearBurst() {
        debounce?.invalidate(); debounce = nil; burstStart = nil; changedPaths.removeAll(); stabilitySnapshot.removeAll(); stabilityOverflow = false
    }
    func scheduleReconnect() {
        guard !paused, !stopping, reconnectTimer == nil else { return }
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: reconnectDelay, repeats: false) { [weak self] _ in
            guard let self = self else { return }; self.reconnectTimer = nil; self.reconnectDelay = min(60, self.reconnectDelay * 2); self.retryEndpoints()
        }
        reconnectTimer?.tolerance = 1
    }
    func retryEndpoints() {
        guard !paused, !stopping, let s = settings else { return }
        guard s.source.valid(), s.target.valid() else { scheduleReconnect(); return }
        reconnectTimer?.invalidate(); reconnectTimer = nil; reconnectDelay = 5
        if busy { pending = true } else { startWatch(); changed() }
    }
    func observeWorkspace() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didWakeNotification] {
            workspaceObservers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self = self, !self.paused, let s = self.settings else { return }
                if !s.source.valid() || !s.target.valid() {
                    self.stopWatch(); self.clearBurst(); if let p = self.process, p.isRunning { p.terminate() }; self.status = "Warte auf ursprüngliche Laufwerke / Ordner"; self.rebuild(); self.scheduleReconnect()
                } else if name == NSWorkspace.didWakeNotification || self.reconnectTimer != nil { self.retryEndpoints() }; self.updateCountdown()
            })
        }
    }
    func notePaths(_ paths: [String]) {
        guard let root = settings?.source.path else { return }
        for path in paths where path.hasPrefix(root + "/") {
            if changedPaths.count >= 512 { stabilityOverflow = true; break }
            changedPaths.insert(path)
        }
        changed()
    }
    func sampleChangedFiles() -> [String: String] {
        var result: [String: String] = [:]
        for path in changedPaths {
            if let a = try? fm.attributesOfItem(atPath: path), a[.type] as? FileAttributeType == .typeRegular {
                result[path] = String(describing: a[.size]) + ":" + String(describing: a[.modificationDate]) + ":" + String(describing: a[.systemFileNumber])
            }
        }
        return result
    }
    func checkStability() {
        guard !paused, !stopping else { clearBurst(); return }
        if busy { pending = true; return }; if editing { debounce = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in self?.checkStability() }; return }
        let sample = sampleChangedFiles()
        if sample != stabilitySnapshot {
            stabilitySnapshot = sample
            debounce = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in self?.checkStability() }; return
        }
        clearBurst(); sync()
    }

    
    @Published var history: [HistoryEntry] = []
    @Published var checksum = UserDefaults.standard.bool(forKey: "checksum")
    @Published var awake = UserDefaults.standard.object(forKey: "awake") as? Bool ?? true
    @Published var transfer = TransferMeter()
    @Published var elapsedText = "00:00:00"
    var planning = false
    var transferDryRun = false
    var activity: NSObjectProtocol?
    var logOffset: UInt64 = 0
    var progressBuffer = ""
    var runStarted = Date()
        var progressTimer: Timer?
    var historyURL: URL { fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FolderSync/history.json") }
    var metadataNotice: Bool {
        !busy && !status.contains("Fehler") && auditResult?.metadataOnlyNotice == true && status.contains("Metadatenabweichungen")
    }
    var hasCurrentIssues: Bool {
        guard !busy else { return false }
        if status.contains("Fehler") || status.contains("unterbrochen") { return true }
        guard let a = auditResult else { return false }
        return !a.inventoryMatches || a.controlError != nil || a.blockingChanges > 0 || (a.metadataDeferred && !a.metadataOnlyNotice)
    }
    var displayStatus: String { hasCurrentIssues && !status.contains("Fehler") ? "Fehler / Sync unvollständig – siehe Protokoll" : (metadataNotice ? "Dateibestand aktuell · Metadaten offen" : status) }
    var statusSymbol: String {
        if checking { return "magnifyingglass.circle" }
        if process != nil { return "arrow.clockwise.circle" }
        if hasCurrentIssues { return "exclamationmark.circle" }; if metadataNotice { return "info.circle" }
        if status.contains("Fehler") || status.contains("Metadatenabweichungen") { return "exclamationmark.circle" }
        if paused { return "pause.circle" }
        if status.contains("Warte") || status.contains("getrennt") { return "externaldrive.badge.exclamationmark" }
        if status.contains("Fehler") || status.contains("unterbrochen") { return "exclamationmark.circle" }
        if status == "Synchronisiert" { return "checkmark.circle" }
        return "arrow.triangle.2.circlepath"
    }
    var statusColor: Color {
        if process != nil || checking { return .blue }; if hasCurrentIssues { return .red }; if metadataNotice { return .secondary }; if status.contains("Warte") || status.contains("getrennt") || status.contains("Metadatenabweichungen") { return .orange }; if status.contains("Fehler") || status.contains("unterbrochen") { return .red }; if status == "Synchronisiert", auditResult?.matches == true { return .green }; if paused { return .gray }; return .secondary
    }
    func saveOptions() { UserDefaults.standard.set(checksum, forKey: "checksum"); UserDefaults.standard.set(awake, forKey: "awake") }
    func record(_ entry: HistoryEntry) {
        history.insert(entry, at: 0); history = Array(history.prefix(500))
        do { try fm.createDirectory(at: historyURL.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(history).write(to: historyURL, options: .atomic) } catch { NSLog("FolderSync history: %@", error.localizedDescription) }
    }
    @objc func showHistory() { openLog() }
    @objc func exportConfig() {
        guard let s = settings else { alert("Zuerst Einstellungen speichern."); return }
        let panel = NSSavePanel(); panel.nameFieldStringValue = "FolderSync-Konfiguration.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys]; try encoder.encode(PortableConfig(source: s.source.path, target: s.target.path, interval: Int(s.interval), automatic: !paused, checksum: checksum, awake: awake, login: SMAppService.mainApp.status == .enabled, efficient: efficient, deleteFirst: deleteFirst, verifyRsync: verifyRsync, nasCompatibility: nasCompatibility, metadataFast: metadataFast)).write(to: url, options: .atomic) } catch { alert(error.localizedDescription) }
    }
    @objc func importConfig() {
        guard !busy else { return }; editing = true; defer { editing = false }
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let c = try JSONDecoder().decode(PortableConfig.self, from: Data(contentsOf: url)); guard c.version == 1, [30,60,300,900,3600,7200,28800].contains(c.interval) else { throw NSError(domain: "FolderSync", code: 4, userInfo: [NSLocalizedDescriptionKey: "Unbekanntes Konfigurationsformat."]) }
            // Imported paths are suggestions only; pause before applying and bind fresh identities on this Mac.
            if !paused { togglePause() }; setup(); draftSource = c.source; draftTarget = c.target; draftInterval = c.interval; draftAuto = false; draftChecksum = c.checksum; draftAwake = c.awake; draftEfficient = c.efficient ?? true; draftDeleteFirst = c.deleteFirst ?? true; draftVerifyRsync = c.verifyRsync ?? false; draftNasCompatibility = c.nasCompatibility ?? false; draftMetadataFast = c.metadataFast ?? false; draftLogin = SMAppService.mainApp.status == .enabled
            alert("Konfiguration geladen. Quelle und Ziel prüfen bzw. neu auswählen und speichern. Automatik und Autostart anschließend bewusst aktivieren. Exportierte Automatik: \(c.automatic ? "An" : "Aus"), Autostart: \(c.login ? "An" : "Aus").")
        } catch { alert(error.localizedDescription) }
    }
    @objc func updateApp() {
        guard !busy else { return }; editing = true; defer { editing = false }
        let a = NSAlert(); a.messageText = L("Lokales Update installieren"); a.informativeText = "Entpacke ein vertrauenswürdiges neueres FolderSync-Paket. Wähle anschließend dessen Installieren.command. Das Skript wird im Terminal geöffnet; dort bestätigst du das Update. Es gibt keinen Online-Update-Server."; a.addButton(withTitle: L("Paket auswählen")); a.addButton(withTitle: L("Abbrechen")); guard a.runModal() == .alertFirstButtonReturn else { return }
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let script = folder.appendingPathComponent("Installieren.command")
        guard fm.fileExists(atPath: script.path), fm.fileExists(atPath: folder.appendingPathComponent("Sources/main.swift").path), let plist = NSDictionary(contentsOf: folder.appendingPathComponent("Info.plist")), plist["CFBundleIdentifier"] as? String == "local.foldersync.mac", let v = plist["CFBundleShortVersionString"] as? String, v.compare(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "4.2.6", options: .numeric) == .orderedDescending else { alert("Kein neueres FolderSync-Paket erkannt."); return }
        let confirm = NSAlert(); confirm.messageText = "Version \(v) öffnen?"; confirm.informativeText = "Nur Pakete aus vertrauenswürdiger Quelle verwenden. Das Installationsskript führt lokalen Code aus. FolderSync wird beendet."; confirm.addButton(withTitle: L("Abbrechen")); confirm.addButton(withTitle: L("Installer öffnen")); guard confirm.runModal() == .alertSecondButtonReturn else { return }
        if NSWorkspace.shared.open(script) { quit() } else { alert("Installer konnte nicht geöffnet werden.") }
    }
    func readProgress() {
        updateRunClock()
        guard !planning, !transferDryRun, let h = try? FileHandle(forReadingFrom: logURL) else { return }; defer { try? h.close() }
        var meter = transfer
        do {
            try h.seek(toOffset: logOffset)
            // Bounded work per tick, including very large batches of tiny files.
            let data = try h.read(upToCount: 1048576) ?? Data(); logOffset += UInt64(data.count)
            progressBuffer += String(decoding: data, as: UTF8.self)
        } catch { return }
        let lines = progressBuffer.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: "\r")))
        progressBuffer = lines.last ?? ""; if progressBuffer.count > 8192 { progressBuffer = ""; meter.invalid = true }
        for raw in lines.dropLast() { meter.consume(raw) }
        meter.sample(ProcessInfo.processInfo.systemUptime)
        transfer = meter; updateIcon()
    }
    func updateRunClock() {
        let n = max(0, Int(Date().timeIntervalSince(runStarted)))
        elapsedText = String(format: "%02d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60)
    }
    func readTransferPlan() -> TransferPlan? {
        guard let h = try? FileHandle(forReadingFrom: logURL) else { return nil }; defer { try? h.close() }
        do {
            let end = try h.seekToEnd()
            try h.seek(toOffset: end > 65536 ? end - 65536 : 0)
            return TransferPlan.parse(String(decoding: try h.readToEnd() ?? Data(), as: UTF8.self))
        } catch { return nil }
    }
    func updateIcon() {
        item.button?.image = NSImage(systemSymbolName: statusSymbol, accessibilityDescription: "FolderSync – " + L(displayStatus)); item.button?.image?.isTemplate = true; item.button?.toolTip = hoverSummary()
    }

    func hoverSummary() -> String {
        var lines = ["FolderSync · " + L(displayStatus), L(last)]
        if let s = settings {
            lines.append(L("Quelle: ") + URL(fileURLWithPath: s.source.path).lastPathComponent)
            lines.append(L("Ziel: ") + URL(fileURLWithPath: s.target.path).lastPathComponent)
        }
        if busy { lines.append(L(checking ? "Vollständigkeit überprüfen" : transfer.phase)); if !checking, let p = transfer.fraction { lines.append(L("Gesamtfortschritt (ca.)") + ": " + String(Int(p * 100)) + " %") } }
        return lines.joined(separator: "\n")
    }

    @Published var draftSource = ""
    @Published var draftTarget = ""
    @Published var draftInterval = 60
    @Published var draftAuto = true
    @Published var previewText = ""
    @Published var preview: SyncPreview?
    @Published var auditResult: FileAudit?
    @Published var checking = false
    @Published var countdown = "–"
    @Published var efficient = UserDefaults.standard.object(forKey: "efficient") as? Bool ?? true
    var logWindow: NSWindow?
    @Published var logFiles: [URL] = []
    var logDirectory: URL { fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/FolderSync", isDirectory: true) }
    var currentLog: URL?
    func saveEfficiency() { UserDefaults.standard.set(efficient, forKey: "efficient"); configureWatch(); rebuild(); updateCountdown() }
    func refreshLogs() {
        logFiles = ((try? fm.contentsOfDirectory(at: logDirectory, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("Sync-") && $0.pathExtension == "log" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    func prepareLog() throws -> URL {
        try fm.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        refreshLogs()
        for old in logFiles.dropFirst(9) { try fm.removeItem(at: old) }
        let stamp = String(format: "%020.6f", Date().timeIntervalSince1970)
        let url = logDirectory.appendingPathComponent("Sync-" + stamp + "-" + UUID().uuidString + ".log")
        guard fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        currentLog = url; refreshLogs(); return url
    }
    func migrateLogs() {
        do {
            try fm.createDirectory(at: logDirectory, withIntermediateDirectories: true)
            for (name, stamp) in [("FolderSync.log.1", "00000000000000000000"), ("FolderSync.log", "00000000000000000001")] {
                let old = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/" + name)
                let dest = logDirectory.appendingPathComponent("Sync-" + stamp + "-Altbestand.log")
                if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: dest.path) { try fm.moveItem(at: old, to: dest) }
            }
            refreshLogs(); for old in logFiles.dropFirst(10) { try fm.removeItem(at: old) }; refreshLogs()
        } catch { NSLog("FolderSync logs: %@", error.localizedDescription) }
    }
    func windowClock(_ visible: Bool) {
        clockTimer?.invalidate(); clockTimer = nil
        if visible { updateCountdown(); clockTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.updateCountdown(); if self?.checking == true { self?.updateRunClock() } } }
    }
    var clockTimer: Timer?
    var cancelled = false
    var busy: Bool { process != nil || checking }
    var previewing = false
    func updateCountdown() {
        if paused { countdown = "Pausiert" }
        else if busy { countdown = "Läuft …" }
        else if let t = timer, t.isValid {
            countdown = IntervalClock.countdown(deadline: t.fireDate, now: Date())
        } else { countdown = "–" }
    }
    func openEndpoint(_ path: String) {
        var directory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &directory), directory.boolValue else { alert("Ordner nicht verfügbar."); return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
    @objc func openSource() { if let s = settings { openEndpoint(s.source.path) } }
    @objc func openTarget() { if let s = settings { openEndpoint(s.target.path) } }
    @objc func cancelSync() {
        guard let p = process, p.isRunning else { return }
        cancelled = true; pending = false; paused = true; draftAuto = false
        UserDefaults.standard.set(true, forKey: "paused")
        configureWatch(); p.terminate(); status = "Abbruch läuft …"; rebuild()
    }
    func parsePreview(from offset: UInt64) -> SyncPreview? {
        guard let h = try? FileHandle(forReadingFrom: logURL) else { return nil }; defer { try? h.close() }
        do {
            try h.seek(toOffset: offset)
            var summary = SyncPreview()
            var carry = Data()
            func count(_ raw: String) {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("*deleting") { summary.deleted += 1 }
                else if line.hasPrefix(">f") || line.hasPrefix("<f") {
                    if line.hasPrefix(">f+++++++") || line.hasPrefix("<f+++++++") { summary.added += 1 } else { summary.updated += 1 }
                } else if line.count > 10 && ["cL", "cd", ".f", ".d", ".L"].contains(String(line.prefix(2))) { summary.other += 1 }
            }
            while let chunk = try h.read(upToCount: 65536), !chunk.isEmpty {
                carry.append(chunk)
                var start = carry.startIndex
                for i in carry.indices where carry[i] == 10 {
                    count(String(decoding: carry[start..<i], as: UTF8.self)); start = carry.index(after: i)
                }
                if start != carry.startIndex { carry.removeSubrange(carry.startIndex..<start) }
                if carry.count > 262144 { return nil }
            }
            if !carry.isEmpty { count(String(decoding: carry, as: UTF8.self)) }
            return summary
        } catch { return nil }
    }
    var editing = false
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    @Published var settings: Settings?
    var timer: Timer?
    var debounce: Timer?
    var safetyTimer: Timer?
    var stream: FSEventStreamRef?
    @Published var process: Process?
    @Published var paused = false
    var pending = false
    var stopping = false
    @Published var status = "Nicht eingerichtet"
    @Published var last = "Noch kein erfolgreicher Sync"
    let fm = FileManager.default
    var logURL: URL { currentLog ?? logDirectory.appendingPathComponent("unused.log") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let data = UserDefaults.standard.data(forKey: "settings") { settings = try? JSONDecoder().decode(Settings.self, from: data) }
        if let data = try? Data(contentsOf: historyURL), let entries = try? JSONDecoder().decode([HistoryEntry].self, from: data) { history = entries }
        paused = UserDefaults.standard.bool(forKey: "paused")
        last = UserDefaults.standard.string(forKey: "last") ?? last
        if let data = UserDefaults.standard.data(forKey: "runDisplay420") { runDisplay = try? JSONDecoder().decode(RunDisplay.self, from: data) }
        observeWorkspace(); migrateLogs(); rebuild(); configureWatch(); if settings != nil && !paused { sync() } else if settings == nil { setup() }
    }
    func rebuild() {
        updateIcon()
        let m = NSMenu()
        func info(_ title: String) { let x = NSMenuItem(title: L(title), action: nil, keyEquivalent: ""); x.isEnabled = false; m.addItem(x) }
        func action(_ title: String, _ selector: Selector, enabled: Bool = true) { let x = NSMenuItem(title: L(title), action: selector, keyEquivalent: ""); x.target = self; x.isEnabled = enabled; m.addItem(x) }
        m.autoenablesItems = false
        let header = NSMenuItem(title: "FolderSync", action: nil, keyEquivalent: ""); header.image = NSApp.applicationIconImage.copy() as? NSImage; header.image?.size = NSSize(width: 24, height: 24); m.addItem(header)
        info(displayStatus); info(last)
        if let s = settings { info("Quelle: " + s.source.path); info("Ziel: " + s.target.path); info(L("Intervall") + ": " + String(Int(s.interval)) + " s") }
        m.addItem(.separator())
        action("Jetzt synchronisieren", #selector(manual), enabled: settings != nil && !busy)
        action("Synchronisierung abbrechen", #selector(cancelSync), enabled: process != nil)
        action("Quelle im Finder öffnen", #selector(openSource), enabled: settings != nil)
        action("Ziel im Finder öffnen", #selector(openTarget), enabled: settings != nil)
        action(paused ? "Fortsetzen" : "Pausieren", #selector(togglePause))
        action("Einstellungen …", #selector(setup))
        action("Protokolle …", #selector(openLog))
        action("Testlauf …", #selector(menuTest), enabled: settings != nil && !busy)
        action("Konfiguration exportieren …", #selector(exportConfig), enabled: settings != nil)
        action("Konfiguration importieren …", #selector(importConfig), enabled: !busy)
        action("Lokales Update …", #selector(updateApp), enabled: !busy)
        let login = NSMenuItem(title: L("Beim Anmelden starten"), action: #selector(toggleLogin), keyEquivalent: ""); login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off; m.addItem(login)
        m.addItem(.separator()); action("Über FolderSync …", #selector(showAbout)); action("Beenden", #selector(quit))
        item.menu = m
    }
    func alert(_ text: String) { NSApp.activate(ignoringOtherApps: true); let a = NSAlert(); a.messageText = "FolderSync"; a.informativeText = L(text); a.runModal() }
    func choose(_ title: String) -> String? {
        let p = NSOpenPanel(); p.title = L(title); p.message = L(title); p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false; p.canCreateDirectories = true
        return p.runModal() == .OK ? p.url?.path : nil
    }
    func overlap(_ a: String, _ b: String) -> Bool { a == b || a.hasPrefix(b == "/" ? "/" : b + "/") || b.hasPrefix(a == "/" ? "/" : a + "/") }
    @objc func setup() {
        if let w = window { if w.isMiniaturized { w.deminiaturize(nil) }; windowClock(true); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        draftSource = settings?.source.path ?? ""
        draftTarget = settings?.target.path ?? ""
        draftInterval = Int(settings?.interval ?? 60)
        draftAuto = !paused
        draftDeleteFirst = deleteFirst; draftVerifyRsync = verifyRsync; draftNasCompatibility = nasCompatibility; draftMetadataFast = metadataFast; draftChecksum = checksum; draftAwake = awake; draftEfficient = efficient; draftLogin = SMAppService.mainApp.status == .enabled
        previewText = ""; preview = nil
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 640), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.delegate = self; w.title = "FolderSync"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: SettingsView(model: self).fixedSize(horizontal: false, vertical: true)); w.contentView = host; w.setContentSize(host.fittingSize)
        window = w; w.center(); w.makeKeyAndOrderFront(nil); windowClock(true); NSApp.activate(ignoringOtherApps: true)
    }
    // Hide only the settings window; preserve drafts, process and sync timers.
    func minimizeToMenuBar() {
        guard let w = window, w.attachedSheet == nil else { return }
        w.orderOut(nil)
        windowClock(false)
    }
    func windowWillClose(_ notification: Notification) { if let w = notification.object as? NSWindow, w === window { windowClock(false); window = nil }; if let w = notification.object as? NSWindow, w === logWindow { logWindow = nil } }
    func windowDidMiniaturize(_ notification: Notification) { if let w = notification.object as? NSWindow, w === window { windowClock(false) } }
    func windowDidDeminiaturize(_ notification: Notification) { if let w = notification.object as? NSWindow, w === window { windowClock(true) } }
    func pick(_ source: Bool) {
        if let path = choose(source ? "Quelle auswählen" : "Ziel auswählen") {
            if source { draftSource = path } else { draftTarget = path }; preview = nil; auditResult = nil
        }
    }
    func candidate() throws -> Settings {
        guard !draftSource.isEmpty, !draftTarget.isEmpty else { throw NSError(domain: "FolderSync", code: 2, userInfo: [NSLocalizedDescriptionKey: "Bitte Quelle und Ziel auswählen."]) }
        let src = try Endpoint.read(draftSource), dst = try Endpoint.read(draftTarget)
        // Never silently rebind a disconnected network mount to a local folder.
        for (old, new) in [(settings?.source, src), (settings?.target, dst)] {
            if let old = old, old.path == new.path, old.network != nil, new.network == nil {
                throw NSError(domain: "FolderSync", code: 7, userInfo: [NSLocalizedDescriptionKey: L("Die ursprüngliche Netzwerkfreigabe ist nicht verbunden.")])
            }
        }
        guard !overlap(src.path, dst.path), src.path != "/", dst.path != "/", !src.conflicts(with: dst) else { throw NSError(domain: "FolderSync", code: 3, userInfo: [NSLocalizedDescriptionKey: "Quelle und Ziel müssen getrennt sein und dürfen nicht ineinander liegen."]) }
        return Settings(source: src, target: dst, interval: Double(draftInterval))
    }
    func apply(run: Bool) {
        guard !busy else { return }
        do {
            let s = try candidate()
            if settings?.source.path != s.source.path || settings?.target.path != s.target.path || settings?.source.valid() != true || settings?.target.valid() != true {
                let a = NSAlert(); a.alertStyle = .critical; a.messageText = L("Ziel wirklich spiegeln?"); a.informativeText = L("Quelle: ") + s.source.path + "\n" + L("Ziel: ") + s.target.path + "\n\n" + L("Löschungen werden auch im Ziel übernommen."); a.addButton(withTitle: L("Abbrechen")); a.addButton(withTitle: L("Spiegelung aktivieren"))
                editing = true; defer { editing = false }
                guard a.runModal() == .alertSecondButtonReturn else { return }
            }
            UserDefaults.standard.set(try JSONEncoder().encode(s), forKey: "settings")
            if settings?.source.path != s.source.path || settings?.target.path != s.target.path { auditResult = nil; preview = nil }; settings = s; metadataFast = draftMetadataFast; UserDefaults.standard.set(metadataFast, forKey: "metadataFast"); nasCompatibility = draftNasCompatibility; UserDefaults.standard.set(nasCompatibility, forKey: "nasCompatibility"); verifyRsync = draftVerifyRsync; UserDefaults.standard.set(verifyRsync, forKey: "verifyRsync"); deleteFirst = draftDeleteFirst; UserDefaults.standard.set(deleteFirst, forKey: "deleteFirstV415"); checksum = draftChecksum; awake = draftAwake; efficient = draftEfficient; saveOptions(); UserDefaults.standard.set(efficient, forKey: "efficient"); if draftLogin != (SMAppService.mainApp.status == .enabled) { toggleLogin() }; draftLogin = SMAppService.mainApp.status == .enabled; paused = !draftAuto; UserDefaults.standard.set(paused, forKey: "paused"); configureWatch(); status = paused ? "Pausiert" : "Bereit"; rebuild()
            if run { editing = false; sync(force: true) }
        } catch { alert(error.localizedDescription) }
    }
    @objc func menuTest() { sync(force: true, dry: true) }
    func test() {
        guard !busy else { return }
        do { let s = try candidate(); sync(force: true, dry: true, override: s) } catch { alert(error.localizedDescription) }
    }
    func stopWatch() { if let st = stream { FSEventStreamStop(st); FSEventStreamInvalidate(st); FSEventStreamRelease(st); stream = nil } }
    func configureWatch() {
        timer?.invalidate(); clearBurst(); stopWatch(); reconnectTimer?.invalidate(); reconnectTimer = nil; reconnectDelay = 5
        guard let s = settings, !paused else { updateCountdown(); return }
        resetIntervalClock()
        if s.source.valid(), s.target.valid() { startWatch() } else { scheduleReconnect() }
    }
    // Separate periodic schedule from event batching and reconnect timers.
    func resetIntervalClock(at date: Date = Date()) {
        timer?.invalidate(); timer = nil
        guard !paused, !stopping, let s = settings else { updateCountdown(); return }
        let t = Timer(fire: IntervalClock.deadline(after: date, interval: s.interval), interval: s.interval, repeats: true) { [weak self] _ in self?.periodicSync() }
        t.tolerance = efficient ? min(5, s.interval * 0.1) : 0
        timer = t
        RunLoop.main.add(t, forMode: .common)
        updateCountdown()
    }
    func periodicSync() {
        guard !paused, !stopping else { return }
        if busy { pending = true; return }
        // A pending file-event stability check will perform the sync itself.
        if debounce?.isValid == true { return }
        if editing { changed(); return }
        sync(); updateCountdown()
    }
    func startWatch() {
        guard stream == nil, let s = settings, s.source.network == nil, s.source.valid(), !paused else { return }
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, _, eventPaths, _, _ in
            guard let info = info else { return }; let app = Unmanaged<App>.fromOpaque(info).takeUnretainedValue(); let paths = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as NSArray; app.notePaths(paths.compactMap { $0 as? String })
        }
        if let st = FSEventStreamCreate(nil, cb, &ctx, [s.source.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)) {
            FSEventStreamSetDispatchQueue(st, DispatchQueue.main)
            if FSEventStreamStart(st) { stream = st } else { FSEventStreamInvalidate(st); FSEventStreamRelease(st) }
        }
    }
    func changed() {
        guard !paused else { return }; if busy { pending = true; return }
        if burstStart == nil { burstStart = Date() }
        stabilitySnapshot.removeAll()
        let elapsed = Date().timeIntervalSince(burstStart ?? Date())
        let delay: TimeInterval = stabilityOverflow || changedPaths.count > 100 || elapsed > 10 ? 8 : (changedPaths.count > 20 ? 5 : 3)
        debounce?.invalidate(); debounce = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.checkStability() }
    }
    @objc func manual() { sync(force: true) }
    func sync(force: Bool = false, dry: Bool = false, override: Settings? = nil) {
        launchSync(force: force, dry: dry, override: override)
    }
    func launchSync(force: Bool = false, dry: Bool = false, override: Settings? = nil) {
        guard (force || !paused), !editing, !stopping, let s = override ?? settings, !busy else { return }
        guard s.source.valid(), s.target.valid() else { stopWatch(); status = "Warte auf ursprüngliche Laufwerke / Ordner"; rebuild(); scheduleReconnect(); return }
        clearBurst(); startWatch()
        do {
            try fm.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            _ = try prepareLog()
            let handle = try FileHandle(forWritingTo: logURL); handle.seekToEndOfFile(); handle.write(Data("\n--- \(Date()) ---\nQuelle: \(s.source.path)\nZiel: \(s.target.path)\n".utf8))
            let outputStart = handle.offsetInFile; cancelled = false; preview = nil; auditResult = nil; logOffset = outputStart; progressBuffer = ""; transfer = TransferMeter(); elapsedText = "00:00:00"; planning = !dry; transferDryRun = dry; runStarted = Date(); let usedChecksum = checksum; let usedVerifyRsync = verifyRsync; let usedNasCompatibility = nasCompatibility && (s.source.network != nil || s.target.network != nil)
            // Exact serialized endpoints, excluding interval: never reuse eligibility across pairs.
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let metadataKey = try encoder.encode(Settings(source: s.source, target: s.target, interval: 0))
            let fastEligible = !dry && metadataFast && usedNasCompatibility && usedVerifyRsync && !usedChecksum && lastFullMetadataKey == metadataKey && lastFullMetadataSync.map { Date().timeIntervalSince($0) >= 0 && Date().timeIntervalSince($0) < 86400 } == true
            var deferredMetadata = false
            var deferredPlan: TransferPlan?
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/rsync")
            var args = ["-rltx", "--links", (deleteFirst ? "--delete-before" : "--delete-after"), "--delay-updates", "--itemize-changes", "--progress", "--stats"]
            if usedChecksum { args.append("--checksum") }
            handle.write(Data(("Löschmodus: " + (deleteFirst ? "--delete-before" : "--delete-after") + "\n").utf8))
            // Never copy or delete macOS volume-management directories.
            for name in excludedNames.sorted() { args += ["--exclude=/" + name] }
            if dry { args.append("--dry-run") }
            args += ["--", s.source.path + "/", s.target.path + "/"]
            if efficient && !force { p.executableURL = URL(fileURLWithPath: "/usr/bin/nice"); p.arguments = ["-n", "10", "/usr/bin/rsync"] + args } else { p.arguments = args }; p.standardOutput = handle; p.standardError = handle; var env = ProcessInfo.processInfo.environment; env["LC_ALL"] = "C"; p.environment = env
            let controlArgs = args.filter { $0 != "--progress" && $0 != "--stats" }
            let controlLowPriority = efficient && !force
            handle.write(Data("Metadata fast mode eligible: \(fastEligible)\n".utf8))
            let runLog = logURL
            p.terminationHandler = { [weak self] done in DispatchQueue.main.async {
                try? handle.close(); guard let self = self else { return }; let wasPlanning = self.planning; self.readProgress(); self.planning = false; self.progressTimer?.invalidate(); self.progressTimer = nil; if let a = self.activity { ProcessInfo.processInfo.endActivity(a); self.activity = nil }; self.process = nil; self.safetyTimer?.invalidate(); self.safetyTimer = nil
                let wasCancelled = self.cancelled
                let skippedTransfer = deferredMetadata
                let skippedPlan = deferredPlan
                let processOK = !wasPlanning && done.terminationReason == .exit && done.terminationStatus == 0 && s.source.valid() && s.target.valid() && !wasCancelled && !self.stopping
                
                self.checking = true; self.status = "Dateibestand wird geprüft …"; self.rebuild()
                DispatchQueue.global(qos: .utility).async {
                    var checked = processOK && !dry ? audit(s) : nil
                    if skippedTransfer { checked?.metadataDeferred = true }
                    if usedVerifyRsync, var a = checked, a.error == nil {
                        do {
                            guard s.source.valid(), s.target.valid() else { throw CocoaError(.fileReadUnknown) }
                            let log = try FileHandle(forWritingTo: runLog); defer { try? log.close() }
                            log.seekToEndOfFile(); log.write(Data("\n--- Read-only post-sync rsync control ---\n".utf8))
                            let offset = log.offsetInFile
                            let control = Process(); control.executableURL = URL(fileURLWithPath: "/usr/bin/rsync")
                            var options = controlArgs
                            guard let i = options.firstIndex(of: "--") else { throw CocoaError(.fileReadUnknown) }
                            options.insert("--dry-run", at: i)
                            if controlLowPriority {
                                control.executableURL = URL(fileURLWithPath: "/usr/bin/nice")
                                options = ["-n", "10", "/usr/bin/rsync"] + options
                            }
                            control.arguments = options; control.environment = env; control.standardOutput = log; control.standardError = log
                            try control.run(); control.waitUntilExit()
                            guard control.terminationReason == .exit, control.terminationStatus == 0, s.source.valid(), s.target.valid() else {
                                throw NSError(domain: "FolderSync.Audit", code: 2, userInfo: [NSLocalizedDescriptionKey: "Read-only rsync control failed (code \(control.terminationStatus))"])
                            }
                            let detail = try readRsyncDetail(logURL: runLog, offset: offset)
                            a.controlChanges = detail.total; a.controlMetadata = detail.metadata; a.controlFinder = detail.finder; a.controlDirectoryTimes = detail.directoryTimes; a.nasCompatibility = usedNasCompatibility
                            a.controlDiagnostics = detail.blockingLines(nasCompatibility: usedNasCompatibility); a.omittedControlDiagnostics = max(0, a.blockingChanges - a.controlDiagnostics.count)
                        } catch { a.controlError = error.localizedDescription }
                        checked = a
                    }
                    let finalAudit = checked
                    let summary = dry && processOK ? self.parsePreview(from: outputStart) : nil
                    DispatchQueue.main.async {
                        self.preview = summary; self.checking = false
                        var checked = finalAudit
                        if var a = checked, !s.source.valid() || !s.target.valid() { a.error = "Endpoint identity changed after verification"; checked = a }
                        self.auditResult = checked
                        if processOK && !dry && !skippedTransfer && usedNasCompatibility && usedVerifyRsync && !usedChecksum, let a = checked, a.inventoryMatches, a.controlError == nil, a.blockingChanges == 0 {
                            self.lastFullMetadataSync = Date(); self.lastFullMetadataKey = metadataKey
                        } else if !dry && (!skippedTransfer || !processOK || checked?.inventoryMatches != true || checked?.controlError != nil || checked?.blockingChanges != 0) {
                            self.lastFullMetadataSync = nil; self.lastFullMetadataKey = nil
                        }
                        let ok = processOK && (dry ? self.preview != nil : checked?.matches == true) && s.source.valid() && s.target.valid()
                        if wasCancelled { self.status = "Abgebrochen – Automatik pausiert" }
                        else if dry { self.previewText = ok ? "Testlauf abgeschlossen – keine Dateien verändert." : "Fehler im Testlauf oder Prüfung – siehe Protokoll."; self.status = ok ? "Bereit" : "Fehler im Testlauf" }
                        else if ok { self.status = "Synchronisiert"; self.last = "Letzter Sync: " + DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium); UserDefaults.standard.set(self.last, forKey: "last") }
                        else if processOK, s.source.valid(), s.target.valid(), let a = checked, a.inventoryMatches, a.controlError == nil, a.blockingChanges == 0, a.hasAdvisories || a.metadataDeferred { self.status = a.metadataDeferred ? "Metadatenabweichungen – Übertragung zurückgestellt" : "Metadatenabweichungen – siehe Protokoll" }
                        else { self.status = "Fehler / Sync unvollständig – siehe Protokoll" }
                        if let h = try? FileHandle(forWritingTo: self.logURL) { h.seekToEndOfFile(); h.write(Data("\nErgebnis: \(self.status), rsync-Code: \(done.terminationStatus) (\(skippedTransfer ? "read-only plan; no transfer" : "transfer/test")), Prüfung: \(checked?.logSummary ?? "not available")\n".utf8)); try? h.close() }
                        let completedAt = Date()
                        let warning = self.status.contains("Metadatenabweichungen")
                        let inventoryVerified = processOK && !dry && checked?.inventoryMatches == true
                        let transferCompleted = !dry && !skippedTransfer && (ok || warning)
                        let deferredBytes = skippedTransfer ? skippedPlan?.bytes : nil
                        let deferredEntries = skippedTransfer ? skippedPlan.flatMap { Int(exactly: $0.files) } : nil
                        if !dry {
                            var display = self.runDisplay.flatMap { $0.endpointKey == metadataKey ? $0 : nil } ?? RunDisplay(endpointKey: metadataKey)
                            display.record(at: completedAt, transfer: transferCompleted, inventory: inventoryVerified, deferredBytes: deferredBytes, deferredEntries: deferredEntries)
                            self.saveRunDisplay(display)
                            if transferCompleted {
                                self.last = "Letzter Sync: " + DateFormatter.localizedString(from: completedAt, dateStyle: .short, timeStyle: .medium)
                                UserDefaults.standard.set(self.last, forKey: "last")
                            }
                        }
                        let outcome = ok ? "Erfolgreich" : (wasCancelled ? "Abgebrochen" : (warning ? (skippedTransfer ? "Metadaten-Schnelllauf" : "Metadatenwarnungen") : "Fehler / unvollständig"))
                        self.record(HistoryEntry(logName: self.currentLog?.lastPathComponent, date: self.runStarted, duration: completedAt.timeIntervalSince(self.runStarted), source: s.source.path, target: s.target.path, result: outcome, dry: dry, checksum: usedChecksum, deferredBytes: deferredBytes, deferredEntries: deferredEntries, inventoryVerified: dry ? nil : inventoryVerified, completedAt: completedAt))
                        if !dry && (ok || warning) { self.resetIntervalClock(at: completedAt) }
                        self.rebuild(); self.updateCountdown()
                        if dry && !self.stopping { if let p = summary { self.alert("Testlauf (keine Änderungen)\nNeu: \(p.added) · Aktualisiert: \(p.updated) · Löschungen: \(p.deleted) · Weitere: \(p.other)") } else { self.alert("Testlauf fehlgeschlagen – siehe Protokolle.") } }
                        if self.stopping { NSApp.reply(toApplicationShouldTerminate: true); return }
                        if !s.source.valid() || !s.target.valid() { self.scheduleReconnect() }; if self.pending { self.pending = false; self.changed() }
                    }
                }
            } }
            guard s.source.valid(), s.target.valid() else { try? handle.close(); status = "Laufwerk getrennt"; rebuild(); scheduleReconnect(); return }
            let startActual = {
                try p.run()
                self.process = p; self.planning = false
                self.status = dry ? "Testlauf …" : "Synchronisierung läuft …"; self.rebuild()
            }
            if dry { try startActual() } else {
                let plan = Process()
                plan.executableURL = p.executableURL
                plan.arguments = (p.arguments ?? []).filter { $0 != "--progress" && (fastEligible || $0 != "--itemize-changes") }
                // Insert before the option terminator so paths remain literal.
                if let i = plan.arguments?.firstIndex(of: "--") { plan.arguments?.insert("--dry-run", at: i) }
                plan.environment = env; plan.standardOutput = handle; plan.standardError = handle
                handle.write(Data("\n--- Read-only transfer estimate ---\n".utf8))
                let planOffset = handle.offsetInFile
                plan.terminationHandler = { [weak self] done in DispatchQueue.main.async {
                    guard let self = self else { return }
                    guard done.terminationStatus == 0, !self.cancelled, !self.stopping, s.source.valid(), s.target.valid() else {
                        p.terminationHandler?(done); return
                    }
                    self.transfer.plan = self.readTransferPlan()
                    if fastEligible, let estimate = self.transfer.plan,
                       let detail = try? readRsyncDetail(logURL: runLog, offset: planOffset, allowStats: true),
                       detail.canDeferMetadata(estimatedFiles: estimate.files) {
                        // No writing rsync is launched. The independent audit and a fresh
                        // read-only control still run; never report complete success.
                        deferredMetadata = true
                        deferredPlan = estimate
                        handle.seekToEndOfFile(); handle.write(Data("\n--- Metadata-only transfer deferred (read-only fast mode) ---\n".utf8))
                        self.logOffset = handle.offsetInFile; self.progressBuffer = ""
                        self.planning = false
                        p.terminationHandler?(done)
                        return
                    }
                    handle.seekToEndOfFile(); handle.write(Data("\n--- Actual synchronization ---\n".utf8))
                    self.logOffset = handle.offsetInFile; self.progressBuffer = ""
                    do { try startActual() } catch {
                        handle.write(Data(("\nFailed to launch rsync: " + error.localizedDescription + "\n").utf8))
                        // The planner exited successfully, but the transfer did not start.
                        self.planning = false; self.progressTimer?.invalidate(); self.progressTimer = nil
                        self.safetyTimer?.invalidate(); self.safetyTimer = nil; self.process = nil
                        if let a = self.activity { ProcessInfo.processInfo.endActivity(a); self.activity = nil }
                        try? handle.close(); self.status = "Fehler / Sync unvollständig – siehe Protokoll"; self.rebuild(); self.updateCountdown()
                        self.record(HistoryEntry(logName: self.currentLog?.lastPathComponent, date: self.runStarted, duration: Date().timeIntervalSince(self.runStarted), source: s.source.path, target: s.target.path, result: "Fehler / unvollständig", dry: false, checksum: usedChecksum))
                    }
                } }
                try plan.run(); process = plan; status = "Quelle und Ziel analysieren"; rebuild()
            }
            if awake { activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled], reason: "FolderSync Synchronisierung") }
            progressTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.readProgress() }
            safetyTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in if !s.source.valid() || !s.target.valid() { if let running = self?.process, running.isRunning { running.terminate() }; self?.safetyTimer?.invalidate() } }

        } catch { status = "Fehler: " + error.localizedDescription; rebuild() }
    }
    @objc func togglePause() { paused.toggle(); draftAuto = !paused; UserDefaults.standard.set(paused, forKey: "paused"); pending = false; if paused { timer?.invalidate(); clearBurst(); reconnectTimer?.invalidate(); reconnectTimer = nil; stopWatch(); status = "Pausiert (laufender Sync wird beendet)"; if process == nil { status = "Pausiert" } } else { configureWatch(); sync() }; rebuild(); updateCountdown() }
    @objc func toggleLogin() { do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }; if SMAppService.mainApp.status == .requiresApproval { alert("Bitte in Systemeinstellungen → Allgemein → Anmeldeobjekte erlauben.") } } catch { alert(error.localizedDescription) }; rebuild() }
    @objc func openLog() {
        refreshLogs()
        if let w = logWindow { w.makeKeyAndOrderFront(nil) } else {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 520), styleMask: [.titled,.closable,.resizable], backing: .buffered, defer: false)
            w.title = L("FolderSync – Protokolle"); w.isReleasedWhenClosed = false; w.delegate = self
            w.contentView = NSHostingView(rootView: ActivityView(model: self)); logWindow = w; w.center(); w.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { stopping = true; timer?.invalidate(); clearBurst(); reconnectTimer?.invalidate(); workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }; stopWatch(); if let p = process { p.terminate(); return .terminateLater }; if checking { return .terminateLater }; return .terminateNow }
}

