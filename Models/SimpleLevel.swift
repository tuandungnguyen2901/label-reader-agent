import Foundation

/// How plain the explanations are. Chosen in Settings, sent to the explainer, and used to pick row titles.
enum SimpleLevel: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Everyday words only. Red 40 shows as "Food dye"; the label name is only in the details.
    case simplest
    /// Everyday word first, the label name small underneath. The default.
    case simple
    /// The label name first, with the proper term (emulsifier, preservative, E-number).
    case detailed

    static let defaultsKey = "explainer.level"
    static let `default`: SimpleLevel = .simple

    var id: String { rawValue }

    /// The saved choice, or the default.
    static func current(_ defaults: UserDefaults = .standard) -> SimpleLevel {
        defaults.string(forKey: defaultsKey).flatMap(SimpleLevel.init(rawValue:)) ?? .default
    }

    var title: String {
        switch self {
        case .simplest: "Simplest"
        case .simple: "Simple"
        case .detailed: "Detailed"
        }
    }

    var summary: String {
        switch self {
        case .simplest: "Everyday words only, like explaining to a kid."
        case .simple: "Everyday words, with the name on the label."
        case .detailed: "The real names and proper terms, still short."
        }
    }

    /// What one row looks like at this level, for the Settings preview: (title, subtitle).
    var example: (title: String, subtitle: String?) {
        switch self {
        case .simplest: ("Food dye", nil)
        case .simple: ("Food dye", "Red 40")
        case .detailed: ("Red 40", "synthetic color (E129)")
        }
    }
}
