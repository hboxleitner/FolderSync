import Foundation

// The dry-run inventory is an estimate, never a promise about a changing tree.
struct TransferPlan {
    var files: Int64
    var bytes: Int64
    static func parse(_ text: String) -> TransferPlan? {
        func value(_ names: [String]) -> Int64? {
            for line in text.components(separatedBy: .newlines) {
                for name in names where line.hasPrefix(name + ":") {
                    let tail = line.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
                    let number = tail.prefix { $0.isASCII && ($0.isNumber || $0 == ",") }
                    if let n = Int64(number.replacingOccurrences(of: ",", with: "")), n >= 0 { return n }
                }
            }
            return nil
        }
        guard let files = value(["Number of regular files transferred", "Number of files transferred"]),
              let bytes = value(["Total transferred file size"]) else { return nil }
        return TransferPlan(files: files, bytes: bytes)
    }
}
struct TransferMeter {
    var plan: TransferPlan?
    var completedFiles: Int64 = 0
    var completedBytes: Int64 = 0
    var currentBytes: Int64 = 0
    var currentFile = ""
    var phase = "Quelle und Ziel analysieren"
    var sawTransfer = false
    var invalid = false
    private var activeFile = false
    private var lastSequence: Int64 = 0
    private var samples: [(TimeInterval, Int64)] = []
    var bytes: Int64 { completedBytes + currentBytes }
    var fraction: Double? {
        guard !invalid, let p = plan, p.files > 0, completedFiles <= p.files, bytes <= p.bytes else { return nil }
        let ratio = p.bytes > 0 ? Double(bytes) / Double(p.bytes) : Double(completedFiles) / Double(p.files)
        return min(0.99, ratio)
    }
    var rate: Double? {
        guard let a = samples.first, let b = samples.last, b.0 - a.0 >= 2 else { return nil }
        return max(0, Double(b.1 - a.1) / (b.0 - a.0))
    }
    mutating func sample(_ time: TimeInterval) {
        samples.append((time, bytes))
        samples.removeAll { time - $0.0 > 6 }
    }
    mutating func consume(_ raw: String) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("*deleting") || line.hasPrefix("deleting ") {
            phase = "Überflüssige Dateien löschen"; currentFile = ""; return
        }
        if line.hasPrefix(">f") || line.hasPrefix("<f") {
            if activeFile { invalid = true }
            currentBytes = 0; activeFile = true; sawTransfer = true
            currentFile = String(line.dropFirst(12)); phase = "Dateien synchronisieren"; return
        }
        guard activeFile else { return }
        let pattern = #"^([0-9][0-9,]*)\s+([0-9]{1,3})%\s+[0-9.]+\S*B/s\s+[0-9]+:[0-9]{2}:[0-9]{2}(?:\s+\((?:xfr|xfer)#([0-9]+),[^)]*\))?\s*$"#
        guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)), let r = Range(m.range(at: 1), in: line), let n = Int64(line[r].replacingOccurrences(of: ",", with: "")), n >= 0 else { return }
        currentBytes = max(currentBytes, n)
        if let r = Range(m.range(at: 3), in: line), let sequence = Int64(line[r]) {
            if sequence != lastSequence + 1 { invalid = true }
            lastSequence = sequence
            completedFiles += 1; completedBytes += currentBytes; currentBytes = 0; activeFile = false
        }
        if let p = plan, completedFiles > p.files || bytes > p.bytes { invalid = true }
    }
}
