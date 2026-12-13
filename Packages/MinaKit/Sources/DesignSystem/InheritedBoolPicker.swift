import MinaCore
import SwiftUI

/// A setting that is inherited unless set here: "Inherit (Off — from the list)", "On", "Off". Shows where the
/// inherited value comes from (the explorable rule).
public struct InheritedBoolPicker: View {
    let title: Text
    let value: Bool?
    let inherited: InheritedValue<Bool>
    let help: Text
    let onChange: (Bool?) -> Void

    /// A picker whose title and help are localized (literals are looked up in the app's String Catalog).
    public init(
        _ title: LocalizedStringResource, value: Bool?, inherited: InheritedValue<Bool>,
        help: LocalizedStringResource, onChange: @escaping (Bool?) -> Void
    ) {
        self.init(title: Text(title), value: value, inherited: inherited, help: Text(help), onChange: onChange)
    }

    /// A picker whose help is shown as is (already localized).
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: LocalizedStringResource, value: Bool?, inherited: InheritedValue<Bool>, help: S,
        onChange: @escaping (Bool?) -> Void
    ) {
        self.init(title: Text(title), value: value, inherited: inherited, help: Text(help), onChange: onChange)
    }

    private init(
        title: Text, value: Bool?, inherited: InheritedValue<Bool>, help: Text, onChange: @escaping (Bool?) -> Void
    ) {
        self.title = title
        self.value = value
        self.inherited = inherited
        self.help = help
        self.onChange = onChange
    }

    public var body: some View {
        Picker(selection: Binding(get: { Choice(value) }, set: { onChange($0.value) })) {
            Text(Self.inheritLabel(inherited)).tag(Choice.inherit)
            Text("On").tag(Choice.on)
            Text("Off").tag(Choice.off)
        } label: {
            title
        }
        .help(help)
    }

    /// "Inherit (Off — from Settings)".
    public static func inheritLabel(_ inherited: InheritedValue<Bool>) -> String {
        let value = inherited.value ? String(localized: "On") : String(localized: "Off")
        return String(
            localized: "Inherit (\(value) — \(inherited.origin.label))",
            comment: "Picker choice: use the inherited value, e.g. Inherit (Off — from the list)")
    }

    private enum Choice: Hashable {
        case inherit, on, off

        init(_ value: Bool?) {
            switch value {
            case nil: self = .inherit
            case true?: self = .on
            case false?: self = .off
            }
        }

        var value: Bool? {
            switch self {
            case .inherit: nil
            case .on: true
            case .off: false
            }
        }
    }
}

#Preview {
    Form {
        InheritedBoolPicker(
            "Remote Control", value: nil, inherited: InheritedValue(value: false, origin: .settings),
            help: "Start sessions with Claude Code's Remote Control", onChange: { _ in })
    }
    .formStyle(.grouped)
    .frame(width: 420)
}
