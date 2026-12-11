import AppKit

/// 带输入框的提示弹窗。
/// NSAlert 的 accessoryView 要等 layout() 之后才挂进窗口,
/// 所以必须先手动布局再设置第一响应者,否则输入框不会获得焦点、默认名也不会被选中。
final class PromptAlert: NSAlert {
    /// 需要获得焦点的输入框。
    var focusedView: NSView?

    override func runModal() -> NSApplication.ModalResponse {
        prepareInputFocus()
        return super.runModal()
    }

    /// 把焦点放到输入框并选中需要替换的内容。单独抽出以便离屏测试验证。
    func prepareInputFocus() {
        guard let focusedView else { return }
        // layout() 之后 accessoryView 才在窗口里,此时设置第一响应者才有效。
        layout()
        window.initialFirstResponder = focusedView
        window.makeFirstResponder(focusedView)
        if let field = focusedView as? PromptTextField {
            field.selectEditableContent()
        } else {
            (focusedView as? NSTextField)?.selectText(nil)
        }
    }
}

/// 成为第一响应者时选中需要替换的内容,方便直接输入。
class PromptTextField: NSTextField {
    /// true 时只选中最后一个扩展名分隔符之前的内容,让后缀保持不变。
    var selectsBaseNameOnly = false

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { selectEditableContent() }
        return accepted
    }

    /// 选中用户需要替换的部分。
    func selectEditableContent() {
        guard let editor = currentEditor() else {
            selectText(nil)
            return
        }
        let text = stringValue as NSString
        guard selectsBaseNameOnly, text.length > 0 else {
            editor.selectedRange = NSRange(location: 0, length: text.length)
            return
        }
        let dot = text.range(of: ".", options: .backwards)
        let length = dot.location == NSNotFound ? text.length : dot.location
        editor.selectedRange = NSRange(location: 0, length: length)
    }
}

/// 密码输入框,获得焦点时全选内容。
final class PromptSecureTextField: NSSecureTextField {
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { selectText(nil) }
        return accepted
    }
}
