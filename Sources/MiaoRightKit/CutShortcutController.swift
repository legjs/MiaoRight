import AppKit
import ApplicationServices
import Carbon
import MiaoRightShared

/// ⌘X 快捷键处理：只在 Finder 前台时读取选中文件并剪切，其他应用保持系统默认。
@MainActor
final class CutShortcutController {
    static let shared = CutShortcutController()
    private var keyMonitor: Any?

    /// 只监听、不拦截。Carbon 全局热键会吞掉按键，导致文本框无法使用 ⌘X。
    func installMonitor() {
        removeMonitor()
        guard !AppGroup.isIsolated else { return }
        let combo = HotkeyCenter.shared.combination(for: .cutFiles)
        let expected = Self.nsModifiers(fromCarbon: combo.modifiers)
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            guard !event.isARepeat,
                  event.keyCode == UInt16(combo.keyCode),
                  event.modifierFlags.intersection([.command, .shift, .option, .control]) == expected else { return }
            Task { @MainActor in CutShortcutController.shared.activate() }
        }
        if keyMonitor == nil {
            NSLog("[CutShortcut] Global key monitor could not be installed; check Accessibility permission.")
        }
    }

    private func removeMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private nonisolated static func nsModifiers(fromCarbon modifiers: Int) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & Int(cmdKey) != 0 { flags.insert(.command) }
        if modifiers & Int(shiftKey) != 0 { flags.insert(.shift) }
        if modifiers & Int(optionKey) != 0 { flags.insert(.option) }
        if modifiers & Int(controlKey) != 0 { flags.insert(.control) }
        return flags
    }

    func activate() {
        if AppGroup.isIsolated { return }
        guard let finder = NSWorkspace.shared.frontmostApplication, finder.bundleIdentifier == "com.apple.finder" else {
            return
        }
        guard !Self.finderHasFocusedTextEditor(finder) else { return }
        guard AutoPaste.isAuthorized() else {
            NSSound.beep()
            NotificationCenter.default.post(name: .init("com.miaoright.requestAccessibility"), object: nil)
            return
        }
        let paths = Self.selectedFinderPaths(of: finder)
        guard !paths.isEmpty else { return }
        let urls = paths.map { URL(fileURLWithPath: $0) }
        Task.detached(priority: .userInitiated) {
            do {
                _ = try NativeActionExecutor.cutItems(urls)
            } catch {
                NSLog("[CutShortcut] cut failed: \(error.localizedDescription)")
            }
        }
    }

    /// Finder 内联重命名或搜索框获得焦点时，⌘X 应交给文本编辑，不移动文件。
    private static func finderHasFocusedTextEditor(_ finder: NSRunningApplication) -> Bool {
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused else { return false }
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element as! AXUIElement, kAXRoleAttribute as CFString, &role) == .success,
              let roleString = role as? String else { return false }
        return ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"].contains(roleString)
    }

    /// 读取 Finder 选中文件路径（辅助功能授权）。
    static func selectedFinderPaths(of finder: NSRunningApplication) -> [String] {
        let element = AXUIElementCreateApplication(finder.processIdentifier)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let window = focused else { return [] }
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXSelectedRowsAttribute as CFString, &selected) == .success,
              let rows = selected as? [AXUIElement] else { return [] }
        var paths: [String] = []
        for row in rows {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(row, kAXValueAttribute as CFString, &value) == .success,
                  let text = value as? String else { continue }
            if let url = Self.resolveFinderRow(text) { paths.append(url) }
        }
        return paths
    }

    /// Finder 行值形如「名称, 日期, 大小…」；按名称在常见目录匹配。
    private static func resolveFinderRow(_ row: String) -> String? {
        let name = row.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard !name.isEmpty else { return nil }
        let manager = FileManager.default
        let home = manager.homeDirectoryForCurrentUser
        for base in [home, home.appendingPathComponent("Desktop"), home.appendingPathComponent("Documents"), home.appendingPathComponent("Downloads")] {
            let candidate = base.appendingPathComponent(name)
            if manager.fileExists(atPath: candidate.path) { return candidate.path }
        }
        return nil
    }
}
