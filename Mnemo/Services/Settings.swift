import Foundation

enum SettingsKey {
    static let retentionDays = "retentionDays"
    static let maxItems = "maxItems"
    static let captureImages = "captureImages"
    static let capturePaused = "capturePaused"
    static let iCloudSync = "iCloudSyncEnabled"
    static let panelEdge = "panelEdge"
    static let openOnHover = "openOnHover"
    static let pasteOnClick = "pasteOnClick"
}

enum SettingsDefault {
    static let retentionDays = 30
    static let maxItems = 1000
}

extension UserDefaults {
    /// 0 means "keep forever".
    var retentionDays: Int { object(forKey: SettingsKey.retentionDays) as? Int ?? SettingsDefault.retentionDays }
    var maxItems: Int { object(forKey: SettingsKey.maxItems) as? Int ?? SettingsDefault.maxItems }
    var captureImages: Bool { object(forKey: SettingsKey.captureImages) as? Bool ?? true }
    var capturePaused: Bool { bool(forKey: SettingsKey.capturePaused) }
    var pasteOnClick: Bool { object(forKey: SettingsKey.pasteOnClick) as? Bool ?? true }
    var openOnHover: Bool { object(forKey: SettingsKey.openOnHover) as? Bool ?? true }
    #if os(macOS)
    var panelEdge: PanelEdge { string(forKey: SettingsKey.panelEdge).flatMap(PanelEdge.init(rawValue:)) ?? .right }
    #endif
}
