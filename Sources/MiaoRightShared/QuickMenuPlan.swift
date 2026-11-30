import Foundation

/// 主窗口预览和 Finder 共用的菜单计划。输入只包含当前选择下可用的动作。
public struct QuickMenuAction: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var icon: String
    public var content: String
    public init(id: UUID, name: String, icon: String, content: String = "") {
        self.id = id; self.name = name; self.icon = icon; self.content = content
    }
}

public struct QuickMenuSection: Equatable, Sendable {
    public var title: String?
    public var icon: String
    public var actions: [QuickMenuAction]
}

public enum QuickMenuPlan {
    public static var compressionChoices: [(title: String, icon: String, parameter: String)] {
        [
            (L10n.text("普通压缩…", "Compress…"), "archivebox", "standard"),
            (L10n.text("加密压缩…", "Encrypt and Compress…"), "lock", "encrypted")
        ]
    }
    public static let applicationBundleIDs: [String: [String]] = [
        "在终端中打开": ["com.apple.Terminal"], "在 iTerm2 中打开": ["com.googlecode.iterm2"],
        "在 Warp 中打开": ["dev.warp.Warp-Stable"], "在 VS Code 中打开": ["com.microsoft.VSCode"],
        "在 Cursor 中打开": ["com.todesktop.230313mzl4w4u92"], "在 Sublime Text 中打开": ["com.sublimetext.4", "com.sublimetext.3"],
        "在 Typora 中打开": ["abnerworks.Typora"], "在 Obsidian 中打开": ["md.obsidian"],
        "在 IDEA 中打开": ["com.jetbrains.intellij", "com.jetbrains.intellij.ce"],
        "在 PyCharm 中打开": ["com.jetbrains.pycharm", "com.jetbrains.pycharm.ce"],
        "在 CLion 中打开": ["com.jetbrains.CLion"], "在 WebStorm 中打开": ["com.jetbrains.WebStorm"],
        "在 GoLand 中打开": ["com.jetbrains.goland"], "在 DataGrip 中打开": ["com.jetbrains.datagrip"],
        "在 Android Studio 中打开": ["com.google.android.studio"], "用 Xcode 打开": ["com.apple.dt.Xcode"]
    ]

    public static func isAvailable(_ action: QuickMenuAction, resolveBundleID: (String) -> URL?) -> Bool {
        if let shortcut = QuickFileShortcut(content: action.content) { return shortcut.isAvailable }
        if action.name == VaultConfig.actionName { return VaultConfig.isAvailable }
        if let path = applicationPath(in: action.content) {
            let url = URL(fileURLWithPath: path)
            return FileManager.default.fileExists(atPath: path) && Bundle(url: url)?.executableURL != nil
        }
        if let ids = applicationBundleIDs[action.name] {
            return ids.contains { resolveBundleID($0) != nil }
        }
        return true
    }
    public static let terminalNames = ["在终端中打开", "在 iTerm2 中打开", "在 Warp 中打开"]
    public static let applicationNames = [
        "在 VS Code 中打开", "在 Cursor 中打开", "在 Sublime Text 中打开", "在 Typora 中打开",
        "在 Obsidian 中打开", "在 IDEA 中打开", "在 PyCharm 中打开", "在 CLion 中打开",
        "在 WebStorm 中打开", "在 GoLand 中打开", "在 DataGrip 中打开", "在 Android Studio 中打开", "用 Xcode 打开"
    ]

    /// 只把单步打开应用归入常用应用,不改变旧多步组合动作的语义。
    public static func applicationPath(in content: String) -> String? {
        guard let data = content.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let steps = json["steps"] as? [[String: Any]], steps.count == 1,
              steps[0]["op"] as? String == "file.openWith",
              let params = steps[0]["params"] as? [String: String],
              let path = params["appPath"], !path.isEmpty else { return nil }
        return path
    }

    public static func isApplication(name: String, content: String) -> Bool {
        applicationNames.contains(name) || applicationPath(in: content) != nil
    }

    public static func applicationTitle(_ action: QuickMenuAction) -> String {
        if let path = applicationPath(in: action.content) {
            return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        }
        if action.name == "用 Xcode 打开" { return "Xcode" }
        return action.name.replacingOccurrences(of: "在 ", with: "").replacingOccurrences(of: " 中打开", with: "")
    }

    public static func title(_ action: QuickMenuAction) -> String {
        if action.name == "加入局域网共享…" { return L10n.text("加入局域网共享", "Add to LAN Sharing") }
        if let shortcut = QuickFileShortcut(content: action.content) { return shortcut.title }
        if destinationPickerKind(action) != nil { return L10n.text("其他位置…", "Other Location…") }
        if action.name == "复制路径" { return L10n.text("复制文件路径", "Copy File Path") }
        if action.name == ActionID.paste { return L10n.text("粘贴到此处", "Paste Here") }
        return ActionNames.name(action.name)
    }

    /// Built-in folder pickers are real actions in the same section as saved destinations.
    /// Keeping them in the shared plan also makes the settings preview match Finder.
    public static func destinationPickerKind(_ action: QuickMenuAction) -> QuickFileShortcut.Kind? {
        switch action.name {
        case "复制到…": .copy
        case "移动到…": .move
        default: nil
        }
    }

    public static func sections(for actions: [QuickMenuAction]) -> [QuickMenuSection] {
        var result: [QuickMenuSection] = []
        var consumed = Set<UUID>()
        func append(_ matches: [QuickMenuAction], title: String? = nil, icon: String) {
            guard !matches.isEmpty else { return }
            result.append(.init(title: title, icon: icon, actions: matches))
            consumed.formUnion(matches.map(\.id))
        }
        append(actions.filter { $0.name == "复制路径" }, icon: "link")
        append(actions.filter { isApplication(name: $0.name, content: $0.content) },
               title: L10n.text("用应用打开", "Open with App"), icon: "app")
        let terminals = terminalNames.flatMap { name in actions.filter { $0.name == name } }
        append(terminals, title: terminals.count > 1 ? L10n.text("在终端打开", "Open in Terminal") : nil, icon: "terminal")
        for name in [ActionID.cut, ActionID.paste] {
            append(actions.filter { $0.name == name }, icon: name == ActionID.cut ? "scissors" : "doc.on.clipboard")
        }
        append(actions.filter { $0.name == "压缩…" }, icon: "archivebox")
        append(actions.filter { $0.name == "解压到当前文件夹" }, icon: "arrow.up.doc")
        for kind in QuickFileShortcut.Kind.allCases {
            let shortcuts = actions.filter { QuickFileShortcut(content: $0.content)?.kind == kind }
            let pickers = actions.filter { destinationPickerKind($0) == kind }
            append(shortcuts + pickers, title: kind.menuTitle, icon: kind.icon)
        }
        append(actions.filter { $0.name == "加入局域网共享…" }, icon: "network")
        append(actions.filter { !consumed.contains($0.id) },
               title: L10n.text("更多操作", "More Actions"), icon: "ellipsis.circle")
        return result
    }
}
