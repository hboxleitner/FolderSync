import Foundation

struct HistoryEntry: Codable, Identifiable {
    var id = UUID(); var logName: String? = nil; var date: Date; var duration: Double; var source: String; var target: String; var result: String; var dry: Bool; var checksum: Bool; var deferredBytes: Int64? = nil; var deferredEntries: Int? = nil; var inventoryVerified: Bool? = nil; var completedAt: Date? = nil
    var presentation: String {
        switch result {
        case "Erfolgreich": return dry ? "Testlauf erfolgreich" : "Synchronisiert"
        case "Metadaten-Schnelllauf": return result
        case "Metadatenwarnungen": return "Synchronisiert mit Metadatenwarnungen"
        case "Metadatenabweichungen": return result // Legacy: cannot infer whether a transfer occurred.
        default: return result
        }
    }
    var severity: String {
        switch result {
        case "Erfolgreich": return "success"
        case "Metadaten-Schnelllauf", "Metadatenwarnungen", "Metadatenabweichungen": return "warning"
        case "Abgebrochen": return "neutral"
        default: return "error"
        }
    }
    var symbol: String {
        if result == "Metadaten-Schnelllauf" { return "bolt.circle.fill" }
        switch severity {
        case "success": return "checkmark.circle.fill"
        case "warning": return "exclamationmark.triangle.fill"
        case "neutral": return "stop.circle.fill"
        default: return "xmark.circle.fill"
        }
    }
}


struct RunDisplay: Codable {
    var endpointKey: Data
    var lastTransfer: Date? = nil
    var lastInventory: Date? = nil
    var deferredBytes: Int64? = nil
    var deferredEntries: Int? = nil
    mutating func record(at date: Date, transfer: Bool, inventory: Bool, deferredBytes: Int64?, deferredEntries: Int?) {
        if transfer { lastTransfer = date }
        if inventory { lastInventory = date }
        self.deferredBytes = deferredBytes
        self.deferredEntries = deferredEntries
    }
}
