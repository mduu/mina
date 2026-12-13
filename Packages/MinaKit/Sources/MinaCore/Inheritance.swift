import Foundation

/// Where an inherited setting got its value (the explorable rule: inherited values show their origin).
public enum SettingOrigin: String, Sendable, Equatable {
    case task, list, group, settings, standard

    /// "from the list", for the "Off — from the list" labels.
    public var label: String {
        switch self {
        case .task: String(localized: "set here", comment: "Origin of an inherited setting")
        case .list: String(localized: "from the list", comment: "Origin of an inherited setting")
        case .group: String(localized: "from the group", comment: "Origin of an inherited setting")
        case .settings: String(localized: "from Settings", comment: "Origin of an inherited setting")
        case .standard: String(localized: "default", comment: "Origin of an inherited setting: the standard value")
        }
    }
}

/// A value resolved along task → list → group → settings, with where it came from.
public struct InheritedValue<Value: Sendable & Equatable>: Sendable, Equatable {
    public var value: Value
    public var origin: SettingOrigin

    public init(value: Value, origin: SettingOrigin) {
        self.value = value
        self.origin = origin
    }

    /// The first level that sets a value, else the standard value.
    public static func resolve(task: Value?, list: Value?, group: Value?, settings: Value?, standard: Value)
        -> InheritedValue
    {
        if let task { return InheritedValue(value: task, origin: .task) }
        if let list { return InheritedValue(value: list, origin: .list) }
        if let group { return InheritedValue(value: group, origin: .group) }
        if let settings { return InheritedValue(value: settings, origin: .settings) }
        return InheritedValue(value: standard, origin: .standard)
    }
}
