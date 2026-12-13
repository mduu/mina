import DesignSystem
import MinaCore
import SwiftUI

/// The detail's optional parts: Remote Control and running on a host.
extension TaskDetailView {
    /// Shows the Remote Control setting with what the task inherits.
    public func remoteControl(inherited: InheritedValue<Bool>) -> Self {
        var view = self
        view.remoteControlInherited = inherited
        return view
    }

    /// Shows which Mac starts the task when it is marked to run.
    public func runTarget(_ target: RunTarget) -> Self {
        var view = self
        view.runTarget = target
        return view
    }

    /// Shows a session section that starts the task on its Mac, in place of the "Run on its host" toggle.
    public func runControl(_ control: RunControl) -> Self {
        var view = self
        view.runControl = control
        return view
    }

    @ViewBuilder var runToggle: some View {
        Toggle("Run on its host", isOn: Binding(get: { task.run }, set: { value in change { $0.run = value } }))
            .help(
                "The host named by the task's context starts a session for it by itself, if that context allows running"
            )
        if task.run, let runTarget {
            Label(
                runTarget.message,
                systemImage: runTarget.isReady ? "desktopcomputer" : "exclamationmark.triangle"
            )
            .font(.caption)
            .foregroundStyle(runTarget.isReady ? palette.text2 : palette.warning)
        }
    }
}
