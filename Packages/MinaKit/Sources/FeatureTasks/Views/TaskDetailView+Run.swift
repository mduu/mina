import DesignSystem
import MinaCore
import SwiftUI

/// The detail's optional parts: Remote Control and starting the task on its Mac (the iPhone).
extension TaskDetailView {
    /// Shows the Remote Control setting with what the task inherits.
    public func remoteControl(inherited: InheritedValue<Bool>) -> Self {
        var view = self
        view.remoteControlInherited = inherited
        return view
    }

    /// Shows a session section that starts the task on its Mac (the iPhone).
    public func runControl(_ control: RunControl) -> Self {
        var view = self
        view.runControl = control
        return view
    }
}
