import Foundation

// Compiled into both the application and the widget extension.
enum SharedLedger {
    static let widgetKind = "TimelyNowTracking"

    static func url() throws -> URL {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "TimelyAppGroup") as? String,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw ConfigurationError.missingContainer
        }
        return container.appendingPathComponent("Timely/ledger.json")
    }

    private enum ConfigurationError: LocalizedError {
        case missingContainer
        var errorDescription: String? { "Timely couldn’t open its shared data container. Check the app group and signing settings." }
    }
}
