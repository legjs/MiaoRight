import AppKit

/// 展示需要键盘输入的模态弹窗，结束后把焦点还给原先的前台应用，
/// 避免用户回答完妙右的弹窗后，键盘仍停留在妙右。
@MainActor
enum ForegroundPrompt {
    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        restoreFocus(to: previous)
        return response
    }

    /// 只在妙右仍是前台应用时把焦点交还给之前的应用；
    /// 用户已经自己切走时不再抢回焦点，避免打断他正在做的事。
    static func restoreFocus(to previous: NSRunningApplication?) {
        guard shouldRestoreFocus(currentPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                                 previousPID: previous?.processIdentifier,
                                 selfPID: ProcessInfo.processInfo.processIdentifier) else { return }
        _ = previous?.activate(options: [.activateAllWindows])
    }

    /// 纯判断，便于离屏测试覆盖。
    static func shouldRestoreFocus(currentPID: pid_t?, previousPID: pid_t?, selfPID: pid_t) -> Bool {
        guard let previousPID, previousPID != selfPID else { return false }
        return currentPID == selfPID
    }
}
