import AppKit
import Combine
import CoreGraphics
import Darwin
import MiaoRightShared
import SwiftUI

/// 妙右需要用户开启的系统权限。访达菜单是核心能力，另外两项按需使用。
enum SystemPermission: String, CaseIterable, Identifiable {
    case finderExtension
    case accessibility
    case fullDiskAccess

    var id: String { rawValue }

    var title: String {
        switch self {
        case .finderExtension:
            L10n.text("Finder 右键菜单", "Finder Menu")
        case .accessibility:
            L10n.text("直接粘贴", "Direct Paste")
        case .fullDiskAccess:
            L10n.text("完整磁盘访问权限", "Full Disk Access")
        }
    }

    var summary: String {
        switch self {
        case .finderExtension:
            L10n.text("必需。没有它，访达里不会出现妙右右键菜单。", "Required. Without it, the MiaoRight menu never appears in Finder.")
        case .accessibility:
            L10n.text("可选。开启后在剪贴板面板选中记录即可直接粘贴。", "Optional. Lets you paste right after picking an item in the clipboard panel.")
        case .fullDiskAccess:
            L10n.text("可选。避免访达操作反复询问访问其他 App 的数据。", "Optional. Stops Finder actions from repeatedly asking for other apps’ data.")
        }
    }

    var instruction: String {
        switch self {
        case .finderExtension:
            L10n.text(
                "在「通用 → 登录项与扩展 → 访达」中打开妙右，然后回到妙右点「重启访达」。",
                "Turn on MiaoRight under General → Login Items & Extensions → Finder, then click Reload Finder in MiaoRight."
            )
        case .accessibility:
            L10n.text(
                "把下面的妙右图标拖进「辅助功能」列表，再打开旁边的开关。也可以点列表里的「＋」选择妙右。",
                "Drag the MiaoRight icon into the Accessibility list, then turn on its switch. You can also click + and choose MiaoRight."
            )
        case .fullDiskAccess:
            L10n.text(
                "把下面的妙右图标拖进「完整磁盘访问权限」列表，再打开旁边的开关。也可以点列表里的「＋」选择妙右。",
                "Drag the MiaoRight icon into the Full Disk Access list, then turn on its switch. You can also click + and choose MiaoRight."
            )
        }
    }

    var isRequired: Bool { self == .finderExtension }

    var supportsDrag: Bool { self != .finderExtension }

    var systemImage: String {
        switch self {
        case .finderExtension: "cursorarrow.click"
        case .accessibility: "hand.raised"
        case .fullDiskAccess: "lock.shield"
        }
    }

    var settingsURL: URL? {
        switch self {
        case .finderExtension:
            URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences")
        case .accessibility:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .fullDiskAccess:
            URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")
        }
    }

    var isAvailableOnThisMac: Bool {
        if self == .fullDiskAccess {
            if #available(macOS 15, *) { return true }
            return false
        }
        return true
    }
}

struct SystemPermissionSnapshot: Sendable {
    var finder: ExtensionStatus = .disabled
    var accessibility = false
    var accessibilityNeedsRestart = false
    var fullDiskAccess = false

    func merging(_ other: SystemPermissionSnapshot) -> SystemPermissionSnapshot {
        let finder: ExtensionStatus
        switch (self.finder, other.finder) {
        case (.active, _), (_, .active):
            finder = .active
        case (.enabledNotRunning, _), (_, .enabledNotRunning):
            finder = .enabledNotRunning
        default:
            finder = .disabled
        }
        return SystemPermissionSnapshot(
            finder: finder,
            accessibility: accessibility || other.accessibility,
            accessibilityNeedsRestart: accessibilityNeedsRestart || other.accessibilityNeedsRestart,
            fullDiskAccess: fullDiskAccess || other.fullDiskAccess
        )
    }

    func isGranted(_ permission: SystemPermission) -> Bool {
        switch permission {
        case .finderExtension: finder != .disabled
        case .accessibility: accessibility
        case .fullDiskAccess: fullDiskAccess
        }
    }
}

enum SystemPermissionChecks {
    static var applicablePermissions: [SystemPermission] {
        SystemPermission.allCases.filter { $0.isAvailableOnThisMac }
    }

    static func snapshot(reusingFinder cachedFinder: ExtensionStatus? = nil) async -> SystemPermissionSnapshot {
        await Task.detached(priority: .utility) {
            let trusted = !AppGroup.isIsolated && AXIsProcessTrusted()
            let preflight = AppGroup.isIsolated ? true : TCCAccessProbe.isGranted("kTCCServiceAccessibility")
            let fdaPreflight = AppGroup.isIsolated ? true : TCCAccessProbe.isGranted("kTCCServiceSystemPolicyAllFiles")
            return SystemPermissionSnapshot(
                finder: cachedFinder ?? ExtensionStatusService.checkStatus(),
                accessibility: trusted,
                accessibilityNeedsRestart: !trusted && preflight == true,
                fullDiskAccess: fdaPreflight == true || (fdaPreflight == nil && FullDiskAccessProbe.isGranted())
            )
        }.value
    }
}

/// Reads the live TCC decision without waiting for a process restart. The
/// private framework is only present on macOS; callers fall back to public APIs.
enum TCCAccessProbe {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int

    static func isGranted(_ service: String) -> Bool? {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY),
              let symbol = dlsym(handle, "TCCAccessPreflight") else { return nil }
        let preflight = unsafeBitCast(symbol, to: Preflight.self)
        switch preflight(service as CFString, nil) {
        case 0: return true
        case 1: return false
        default: return nil
        }
    }
}

/// 完整磁盘访问权限没有公开 API。TCC 数据库在授权后才能真正打开，
/// 未授权时 open 会被系统拒绝，因此用能否打开受保护文件判断。
enum FullDiskAccessProbe {
    static func isGranted() -> Bool {
        guard !AppGroup.isIsolated else { return true }
        let home = NSHomeDirectory()
        let candidates = [
            home + "/Library/Application Support/com.apple.TCC/TCC.db",
            home + "/Library/Messages/chat.db",
            home + "/Library/Safari/History.db"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            guard let handle = FileHandle(forReadingAtPath: path) else { return false }
            try? handle.close()
            return true
        }
        return false
    }
}

enum GuideArrowDirection {
    case right
    case left
    case down

    var systemImage: String {
        switch self {
        case .right: "arrow.right"
        case .left: "arrow.left"
        case .down: "arrow.down"
        }
    }
}

@MainActor
final class PermissionStatusModel: ObservableObject {
    @Published private(set) var snapshot = SystemPermissionSnapshot()
    @Published var arrowDirection: GuideArrowDirection = .right
    private var monitor: Task<Void, Never>?

    func start() {
        guard monitor == nil else { return }
        monitor = Task { [weak self] in
            var cachedFinder: ExtensionStatus?
            var lastFinderCheck = Date.distantPast
            while !Task.isCancelled {
                let refreshFinder = cachedFinder == nil || Date().timeIntervalSince(lastFinderCheck) > 5
                let next = await SystemPermissionChecks.snapshot(reusingFinder: refreshFinder ? nil : cachedFinder)
                guard !Task.isCancelled else { return }
                if refreshFinder {
                    cachedFinder = next.finder
                    lastFinderCheck = Date()
                }
                self?.snapshot = next
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
    }
}

/// 统一权限引导：启动时自动检测，缺少权限时把引导贴在系统设置窗口旁边；
/// 授权完成后引导里会立即变成「已授权」。
@MainActor
public final class PermissionGuide: NSObject, NSWindowDelegate {
    public static let shared = PermissionGuide()

    private var panel: NSPanel?
    private var placementTask: Task<Void, Never>?
    private var resizeCancellable: AnyCancellable?
    private var activationObserver: NSObjectProtocol?
    private var hiddenForAuthentication = false
    private let status = PermissionStatusModel()

    private override init() {
        super.init()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            Task { @MainActor in
                self?.handleActivation(of: application.bundleIdentifier)
            }
        }
    }

    /// 系统要求输入密码时会激活 SecurityAgent，此时先收起面板，
    /// 避免浮窗盖住认证窗口或影响密码输入。
    private func handleActivation(of bundleIdentifier: String?) {
        guard let panel else { return }
        if bundleIdentifier == "com.apple.SecurityAgent" {
            if panel.isVisible {
                hiddenForAuthentication = true
                panel.orderOut(nil)
            }
        } else if bundleIdentifier == "com.apple.systempreferences", hiddenForAuthentication {
            hiddenForAuthentication = false
            panel.orderFrontRegardless()
        }
    }

    private static let autoPromptVersionKey = "permissionGuide.autoPromptVersion"

    public func presentIfNeeded() {
        guard !AppGroup.isIsolated else { return }
        guard !AppGroup.standardDefaults.bool(forKey: AppUpdateService.relaunchPendingKey) else { return }
        guard !ProcessInfo.processInfo.arguments.contains("--miaoright-execution-requested") else { return }
        Task {
            var snapshot = await SystemPermissionChecks.snapshot()
            if SystemPermissionChecks.applicablePermissions.contains(where: { !snapshot.isGranted($0) }) {
                // 刚启动时 TCC 与扩展登记可能尚未就绪，稍后复检一次，避免误报。
                try? await Task.sleep(for: .milliseconds(800))
                snapshot = snapshot.merging(await SystemPermissionChecks.snapshot())
            }
            let unauthorized = SystemPermissionChecks.applicablePermissions.filter { !snapshot.isGranted($0) }
            guard !unauthorized.isEmpty else {
                AppGroup.standardDefaults.removeObject(forKey: Self.autoPromptVersionKey)
                return
            }
            // 全部授权后自动清除记录；用户点过「稍后」的版本只在首次启动时提醒一次。
            let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
            let dismissed = AppGroup.standardDefaults.string(forKey: Self.autoPromptVersionKey)
            guard dismissed != version else { return }
            AppGroup.standardDefaults.set(version, forKey: Self.autoPromptVersionKey)
            show()
        }
    }

    func show(focus: SystemPermission? = nil) {
        guard !AppGroup.isIsolated else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel

        if let focus {
            openSettings(for: focus, reposition: false)
        }

        if !panel.isVisible {
            if let area = screenForGuide()?.visibleFrame {
                panel.layoutIfNeeded()
                panel.setFrameTopLeftPoint(NSPoint(
                    x: area.midX - panel.frame.width / 2,
                    y: area.maxY - 80
                ))
            }
            status.start()
            observePanelSize()
            panel.orderFrontRegardless()
        }

        if focus != nil {
            placeBesideSystemSettings()
        }
    }

    func openSettings(for permission: SystemPermission, reposition: Bool = true) {
        guard let url = permission.settingsURL else { return }
        if !NSWorkspace.shared.open(url) {
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: "/System/Applications/System Settings.app"),
                configuration: NSWorkspace.OpenConfiguration(),
                completionHandler: nil
            )
        }
        if reposition, panel?.isVisible == true {
            placeBesideSystemSettings()
        }
    }

    func close() {
        panel?.orderOut(nil)
        status.stop()
        resizeCancellable = nil
        Task {
            let snapshot = await SystemPermissionChecks.snapshot()
            let allGranted = SystemPermissionChecks.applicablePermissions.allSatisfy { snapshot.isGranted($0) }
            if !allGranted {
                let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
                AppGroup.standardDefaults.set(version, forKey: Self.autoPromptVersionKey)
            } else {
                AppGroup.standardDefaults.removeObject(forKey: Self.autoPromptVersionKey)
            }
        }
    }

    /// 辅助功能授权有时要等进程重启才生效，引导里提供直接重开的入口。
    func reopenApp() {
        guard !AppGroup.isIsolated else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; open \"\(Bundle.main.bundleURL.path)\""]
        try? task.run()
        NSApp.terminate(nil)
    }

    public func windowWillClose(_: Notification) {
        status.stop()
        resizeCancellable = nil
    }

    private func makePanel() -> NSPanel {
        let root = PermissionGuideView(appURL: Bundle.main.bundleURL, status: status) { [weak self] in
            self?.close()
        }
        let panel = NSPanel(contentViewController: NSHostingController(rootView: root))
        panel.styleMask = [.titled, .closable, .nonactivatingPanel]
        // 引导面板只负责显示和拖拽，绝不能抢键盘焦点，否则系统授权弹窗里输入密码会失效。
        panel.becomesKeyOnlyIfNeeded = true
        panel.title = L10n.text("系统权限", "System Permissions")
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        return panel
    }

    private func observePanelSize() {
        guard resizeCancellable == nil else { return }
        resizeCancellable = status.$snapshot
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, let panel = self.panel, let content = panel.contentView else { return }
                content.layoutSubtreeIfNeeded()
                let fitting = content.fittingSize
                guard fitting.height > 0, abs(fitting.height - panel.contentLayoutRect.height) > 1 else { return }
                panel.setContentSize(fitting)
            }
    }

    private func screenForGuide() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSApp.keyWindow?.screen
            ?? NSScreen.screens.first { $0.frame.contains(mouse) }
            ?? NSScreen.main
    }

    private func placeBesideSystemSettings() {
        guard let panel else { return }
        placementTask?.cancel()
        placementTask = Task {
            // System Settings needs a moment to activate and lay out the pane.
            var previousFrame: CGRect?
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(3)
            while clock.now < deadline {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                let frame = settingsWindowFrame()
                if let frame, frame == previousFrame,
                   let screen = NSScreen.screens.max(by: {
                       overlap(frame, $0.frame) < overlap(frame, $1.frame)
                   }), overlap(frame, screen.frame) > 0 {
                    panel.layoutIfNeeded()
                    place(panel, beside: frame, within: screen.visibleFrame)
                    panel.orderFrontRegardless()
                    return
                }
                previousFrame = frame
            }
        }
    }

    private func settingsWindowFrame() -> CGRect? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == "com.apple.systempreferences",
              let primaryScreen = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }

        // Quartz uses a top-left origin on the primary display. AppKit uses bottom-left.
        for window in windows where window[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier {
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 0, frame.height > 0 else { continue }
            return CGRect(x: frame.minX, y: primaryScreen.frame.maxY - frame.maxY,
                          width: frame.width, height: frame.height)
        }
        return nil
    }

    private func overlap(_ frame: CGRect, _ screen: CGRect) -> CGFloat {
        let intersection = frame.intersection(screen)
        return intersection.width * intersection.height
    }

    private func place(_ panel: NSPanel, beside settings: CGRect?, within area: CGRect) {
        let gap: CGFloat = 12
        let width = panel.frame.width
        let height = panel.frame.height
        let minX = area.minX + gap
        let maxX = max(minX, area.maxX - width - gap)
        let x: CGFloat
        var top = area.maxY - gap
        if let settings {
            let left = settings.minX - area.minX
            let right = area.maxX - settings.maxX
            if left >= width + 2 * gap {
                x = settings.minX - width - gap
                top = settings.maxY
            } else if right >= width + 2 * gap {
                x = settings.maxX + gap
                top = settings.maxY
            } else if area.maxY - settings.maxY >= height + 2 * gap {
                x = settings.minX
            } else if settings.minY - area.minY >= height + 2 * gap {
                x = settings.minX
                top = settings.minY - gap
            } else {
                x = left >= right ? minX : maxX
            }
        } else {
            x = minX
        }
        let minTop = min(area.minY + height + gap, area.maxY - gap)
        panel.setFrameTopLeftPoint(NSPoint(
            x: min(max(x, minX), maxX),
            y: min(max(top, minTop), area.maxY - gap)
        ))
        if let settings {
            if panel.frame.maxX <= settings.minX + 1 {
                status.arrowDirection = .right
            } else if panel.frame.minX >= settings.maxX - 1 {
                status.arrowDirection = .left
            } else {
                status.arrowDirection = .down
            }
        }
    }
}

private struct PermissionGuideView: View {
    let appURL: URL
    @ObservedObject var status: PermissionStatusModel
    let onClose: () -> Void

    private var permissions: [SystemPermission] { SystemPermissionChecks.applicablePermissions }
    private var allGranted: Bool { permissions.allSatisfy { status.snapshot.isGranted($0) } }
    private var hasDragPermission: Bool {
        permissions.contains { permission in
            permission.supportsDrag && !status.snapshot.isGranted(permission)
                && !(permission == .accessibility && status.snapshot.accessibilityNeedsRestart)
        }
    }

    private func needsRestart(_ permission: SystemPermission) -> Bool {
        permission == .accessibility && status.snapshot.accessibilityNeedsRestart
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text("设置妙右的系统权限", "Set Up MiaoRight Permissions"))
                    .font(.system(size: 15, weight: .semibold))
                Text(L10n.text(
                    "妙右会自动检测。在系统设置里完成后，这里会立即显示「已授权」。",
                    "MiaoRight checks automatically. Once you finish in System Settings, each item shows Authorized."
                ))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(permissions) { permission in
                    permissionRow(permission)
                    if permission != permissions.last {
                        Divider().padding(.leading, 30)
                    }
                }
            }

            if hasDragPermission {
                Text(L10n.text(
                    "拖动图标时，系统设置窗口可以一直开着。",
                    "Keep the System Settings window open while you drag the icon."
                ))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            }

            HStack(spacing: 10) {
                Text(allGranted
                    ? L10n.text("全部完成，可以回到访达使用了。", "All set. Head back to Finder.")
                    : L10n.text("完成后再回到访达试试。", "Finish these, then try Finder again."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(allGranted ? L10n.text("完成", "Done") : L10n.text("稍后", "Later"), action: onClose)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func permissionRow(_ permission: SystemPermission) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: permission.systemImage)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(permission.title).font(.system(size: 12, weight: .medium))
                        if permission.isRequired {
                            Text(L10n.text("必需", "Required"))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        }
                    }
                    Text(needsRestart(permission)
                        ? L10n.text("已授权，重启妙右后即可直接粘贴。", "Authorized. Reopen MiaoRight to use direct paste.")
                        : (status.snapshot.isGranted(permission) ? permission.instruction : permission.summary))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                statusControl(permission)
            }
            if permission.supportsDrag, !status.snapshot.isGranted(permission), !needsRestart(permission) {
                HStack(spacing: 12) {
                    AppBundleDragIcon(appURL: appURL)
                        .frame(width: 76, height: 76)
                        .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                        .accessibilityLabel(L10n.text("拖拽妙右应用图标", "Drag the MiaoRight app icon"))
                    DragArrowIndicator(direction: status.arrowDirection)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(permission == .accessibility
                            ? L10n.text("按住图标拖到「辅助功能」列表", "Drag the icon into the Accessibility list")
                            : L10n.text("按住图标拖到「完整磁盘访问权限」列表", "Drag the icon into the Full Disk Access list"))
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                        Text(appURL.path).font(.system(size: 9)).foregroundStyle(.tertiary)
                            .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    }.fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 30)
            }
            if permission == .fullDiskAccess, !status.snapshot.isGranted(permission) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.text(
                        "如果列表里已有同名的妙右，请确认它指向下面这个路径；旧副本不会共享授权。",
                        "If a MiaoRight entry already exists, make sure it points to the path below. Older copies do not share the grant."
                    ))
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    Button(L10n.text("在访达中显示", "Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([appURL])
                    }.controlSize(.mini).fixedSize()
                }
                .padding(.leading, 30)
            }
            if permission == .accessibility {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.text(
                        "开关已经打开、这里仍未显示已授权时，重新打开妙右即可生效。",
                        "If the switch is on but this still is not Authorized, reopen MiaoRight to apply it."
                    ))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    Button(L10n.text("重新打开", "Reopen")) { PermissionGuide.shared.reopenApp() }
                        .controlSize(.mini)
                        .fixedSize()
                }
                .padding(.leading, 30)
            }
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func statusControl(_ permission: SystemPermission) -> some View {
        if permission == .finderExtension, status.snapshot.finder == .enabledNotRunning {
            Button(L10n.text("重启访达", "Reload Finder")) {
                FinderControl.restartFinder()
            }
            .controlSize(.small)
            .fixedSize()
        } else if needsRestart(permission) {
            Button(L10n.text("重启妙右", "Reopen MiaoRight")) { PermissionGuide.shared.reopenApp() }
                .controlSize(.small).fixedSize()
        } else if status.snapshot.isGranted(permission) {
            Label(L10n.text("已授权", "Authorized"), systemImage: "checkmark.circle.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.green)
                .labelStyle(.titleAndIcon)
                .fixedSize()
        } else {
            Button(L10n.text("去开启", "Open")) {
                PermissionGuide.shared.openSettings(for: permission)
            }
            .controlSize(.small)
            .fixedSize()
        }
    }
}

private struct DragArrowIndicator: View {
    let direction: GuideArrowDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0

    var body: some View {
        Image(systemName: direction.systemImage)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(.tint)
            .frame(width: 30, height: 30)
            .offset(offsetVector)
            .opacity(reduceMotion ? 1 : 0.85)
            .accessibilityHidden(true)
            .onAppear(perform: startAnimating)
            .onChange(of: direction) { _, _ in
                offset = 0
                startAnimating()
            }
    }

    private var offsetVector: CGSize {
        switch direction {
        case .right: CGSize(width: offset, height: 0)
        case .left: CGSize(width: -offset, height: 0)
        case .down: CGSize(width: 0, height: offset)
        }
    }

    private func startAnimating() {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 1.7).repeatForever(autoreverses: true)) {
            offset = 8
        }
    }
}

private struct AppBundleDragIcon: NSViewRepresentable {
    let appURL: URL

    func makeNSView(context: Context) -> DragView {
        let view = DragView()
        view.imageScaling = .scaleProportionallyUpOrDown
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: DragView, context: Context) {
        view.appURL = appURL
        view.image = NSWorkspace.shared.icon(forFile: appURL.path)
    }

    final class DragView: NSImageView, NSDraggingSource {
        var appURL: URL?

        override func mouseDragged(with event: NSEvent) {
            guard let appURL, let image else { return }
            let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
            item.setDraggingFrame(bounds, contents: image)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            [.copy, .link]
        }
    }
}
