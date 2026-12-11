import AppKit
import MiaoRightShared
import SwiftUI

/// 主窗口内的两组偏好;不再把所有设置堆在同一长页面。
struct SettingsView: View {
    var page: PreferencePage = .general
    var updateRequestID: Int = 0
    @Environment(MonitoredFolderService.self) private var folders
    @Environment(\.colorScheme) private var colorScheme
    @State private var history = ClipboardHistoryService.shared
    @State private var status: ExtensionStatus?
    @State private var authorized = AutoPaste.isAuthorized()
    @State private var accessibilityNeedsRestart = false
    @State private var appearance = AppearanceManager.current
    @State private var loginState = AppPolicies.loginItemState()
    @State private var loginError: String?
    @State private var updates = AppUpdateService.shared
    @State private var focusUpdateResult = false
    @State private var menuBarIcon = AppPreferences.showMenuBarIcon
    @State private var dockIcon = AppPreferences.showDockIcon
    @State private var allFolders = MonitoredFolders.monitorAllFoldersEnabled
    @State private var maxItems = ClipboardStore.maxItems
    @State private var confirmingClear = false
    @State private var error: String?
    @State private var fullDiskAccess = false
    @State private var showAcknowledgements = false
    @AppStorage(AppPreferences.showActionNotificationsKey) private var showNotifications = true
    @AppStorage(ClipboardHistoryService.autoPasteKey) private var autoPaste = true
    @AppStorage(SharedDefaults.showOpenMainWindowMenuItemKey, store: SharedDefaults.userDefaults) private var showSettingsItem = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if page == .clipboard { clipboard }
                    else { general }
                    if let error { Text(error).font(.system(size: 12)).foregroundStyle(.red).padding(.top, 14) }
                }.frame(maxWidth: 640, alignment: .leading).padding(28).frame(maxWidth: .infinity)
            }
            .task(id: updateRequestID) {
                guard page == .general, updateRequestID > 0 else { return }
                focusUpdateResult = true
                await Task.yield()
                proxy.scrollTo("software-update", anchor: .top)
            }
            .onChange(of: updates.isChecking) { _, isChecking in
                guard !isChecking, focusUpdateResult else { return }
                focusUpdateResult = false
                proxy.scrollTo("software-update", anchor: .top)
            }
        }
        .defaultAppStorage(AppGroup.standardDefaults)
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await refresh() } }
        .confirmationDialog(L10n.text("清除未收藏的剪贴板历史？", "Clear unfavorited clipboard history?"), isPresented: $confirmingClear) {
            Button(L10n.text("清除历史", "Clear History"), role: .destructive) { history.clearUnfavoritedHistory() }
            Button(L10n.text("取消", "Cancel"), role: .cancel) {}
        } message: { Text(L10n.text("未收藏的文字、图片和文件记录将被清除，收藏条目会保留。此操作无法撤销。", "Unfavorited text, image and file records will be removed. Favorites will be kept. This cannot be undone.")) }
    }

    private var clipboard: some View {
        VStack(alignment: .leading, spacing: 0) {
            PreferenceHeader(title: L10n.text("剪贴板", "Clipboard"), subtitle: L10n.text("找回刚才复制的文字、图片和文件。", "Find recently copied text, images, and files."))
            PreferenceRow(title: L10n.text("记录剪贴板历史", "Record Clipboard History"), icon: "clock.arrow.circlepath", detail: L10n.text("仅保存在这台 Mac 上，可随时暂停", "Saved only on this Mac; pause at any time")) {
                Toggle(L10n.text("记录剪贴板历史", "Record Clipboard History"), isOn: Binding(get: { history.recordingEnabled }, set: { history.setRecordingEnabled($0) })).labelsHidden().toggleStyle(.switch)
            }
            PreferenceRow(title: L10n.text("剪切快捷键", "Cut Shortcut"), icon: "scissors",
                          detail: L10n.text("在 Finder 前台时剪切选中文件；其他应用保持原生剪切", "Cuts selected files when Finder is frontmost; other apps keep native cut")) {
                HotkeyRecorderView(shortcut: .cutFiles)
            }
            PreferenceRow(title: L10n.text("呼出快捷键", "Toggle Shortcut"), icon: "keyboard") { HotkeyRecorderView() }
            PreferenceRow(title: L10n.text("粘贴倒数第二条", "Paste Second-Most-Recent Item"), icon: "doc.on.clipboard",
                          detail: L10n.text("粘贴后，⌘V 仍可粘贴原来的内容", "Afterward, ⌘V still pastes the original clipboard")) {
                HotkeyRecorderView(shortcut: .previousItem)
            }
            PreferenceRow(title: L10n.text("选中后直接粘贴", "Paste on Select"), icon: "return",
                          detail: accessibilityNeedsRestart
                              ? L10n.text("辅助功能已开启，重启妙右后生效。", "Accessibility is enabled; reopen MiaoRight to apply.")
                              : (authorized ? L10n.text("在面板中选中记录即可直接粘贴", "Select an item in the panel to paste it directly")
                                            : L10n.text("需要辅助功能授权", "Requires Accessibility permission"))) {
                if authorized {
                    Toggle(L10n.text("选中后直接粘贴", "Paste on Select"), isOn: $autoPaste).labelsHidden().toggleStyle(.switch)
                } else if accessibilityNeedsRestart {
                    Button(L10n.text("重启妙右", "Reopen MiaoRight")) { PermissionGuide.shared.reopenApp() }
                } else {
                    Button(L10n.text("去授权", "Authorize")) { AutoPaste.openAuthorizationSettings() }
                }
            }
            PreferenceRow(title: L10n.text("历史保留时间", "Keep History For"), icon: "calendar", detail: L10n.text("超出保留时间的记录会自动清除", "Older records are removed automatically")) {
                Picker(L10n.text("历史保留时间", "Keep History For"), selection: Binding(get: { history.retentionDays }, set: { history.setRetentionDays($0) })) {
                    Text(L10n.text("7 天", "7 Days")).tag(7)
                    Text(L10n.text("30 天", "30 Days")).tag(30)
                    Text(L10n.text("直到手动清理", "Until Cleared")).tag(0)
                }.labelsHidden().fixedSize()
            }
            Button(L10n.text("查看历史记录", "Show History")) { ClipboardFloatingPanel.shared.slideIn() }
                .buttonStyle(.borderedProminent).controlSize(.regular).padding(.top, 24)
            Text(history.recordingEnabled
                 ? L10n.text("面板关闭后仍会记录；关闭“记录剪贴板历史”才会暂停。", "Closing the panel keeps recording. Turn off “Record Clipboard History” to pause.")
                 : L10n.text("记录已暂停。再次开启时只记录新的复制内容。", "Recording paused. Resuming captures only new copies."))
                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 12)
            FavoriteSnippetsPreferencesView().padding(.top, 20)
            DisclosureGroup(L10n.text("存储与清理", "Storage and Cleanup")) {
                VStack(alignment: .leading, spacing: 0) {
                    PreferenceRow(title: L10n.text("记录条数上限", "Item Limit"), icon: "list.number", detail: L10n.text("收藏不计入上限，也不会自动过期", "Favorites do not count toward the limit and never expire automatically")) {
                        Stepper("\(maxItems)", value: $maxItems, in: 10...1000, step: 10).fixedSize()
                            .onChange(of: maxItems) { _, value in AppGroup.standardDefaults.set(value, forKey: ClipboardStore.maxItemsKey) }
                    }
                    PreferenceRow(title: L10n.text("保存位置", "Storage Location"), icon: "folder", detail: ClipboardStore.cacheDirectory.path) {
                        Button(L10n.text("更改…", "Change…")) { changeCacheDirectory() }
                    }
                    PreferenceRow(title: L10n.text("清除未收藏历史", "Clear Unfavorited History"), icon: "trash", detail: L10n.text("保留收藏条目，不影响原文件", "Keep favorites without changing original files")) {
                        Button(L10n.text("清除…", "Clear…"), role: .destructive) { confirmingClear = true }
                    }
                }
            }.disclosureGroupStyle(PreferenceDisclosureStyle(icon: "externaldrive", summary: L10n.text("记录上限、保存位置与历史清理", "History limit, storage location, and cleanup"))).padding(.top, 20)
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 0) {
            PreferenceHeader(title: L10n.text("通用", "General"), subtitle: L10n.text("设置一次，之后随手使用。", "Set it up once, then keep it close at hand."))
            setupChecklist
            systemPermissions
            PreferenceRow(title: L10n.text("登录时启动", "Launch at Login"), icon: "power", detail: loginDetail) {
                Toggle(L10n.text("登录时启动", "Launch at Login"), isOn: Binding(get: { loginState.isRequested }, set: { setLoginEnabled($0) }))
                    .labelsHidden().toggleStyle(.switch)
            }
            if loginState == .requiresApproval || loginError != nil {
                HStack(alignment: .top, spacing: 12) {
                    Text(loginError ?? L10n.text("还需要在系统设置中允许妙右登录时启动。", "Allow MiaoRight to launch at login in System Settings."))
                        .font(.system(size: 12)).foregroundStyle(loginError == nil ? Color.secondary : Color.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(L10n.text("系统设置…", "System Settings…")) { AppPolicies.openLoginItemSettings() }.controlSize(.small)
                }.padding(.vertical, 12)
            }
            PreferenceRow(title: L10n.text("语言", "Language"), icon: "globe") {
                Picker(L10n.text("语言", "Language"), selection: Binding(
                    get: { AppLanguage(rawValue: AppGroup.userDefaults?.string(forKey: L10n.storageKey) ?? "") ?? .system },
                    set: { L10n.setLanguage($0) }
                )) { ForEach(AppLanguage.allCases, id: \.self) { Text($0.displayName).tag($0) } }.labelsHidden().fixedSize()
            }
            PreferenceRow(title: L10n.text("外观", "Appearance"), icon: "circle.lefthalf.filled", detail: L10n.text("设置妙右窗口的浅色或深色外观", "Choose a light or dark appearance for MiaoRight")) {
                Picker(L10n.text("外观", "Appearance"), selection: $appearance) {
                    ForEach(AppearanceMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                // Recreate the native menu when the appearance changes so it cannot reuse stale colors.
                .id(appearance)
                .id(colorScheme)
            }
            .onChange(of: appearance) { _, mode in AppearanceManager.current = mode }
            PreferenceRow(title: L10n.text("生效范围", "Where to Show Actions"), icon: "folder") {
                Picker(L10n.text("生效范围", "Where to Show Actions"), selection: $allFolders) {
                    Text(L10n.text("所有文件夹", "All Folders")).tag(true)
                    Text(L10n.text("指定文件夹", "Selected Folders")).tag(false)
                }.labelsHidden().fixedSize().onChange(of: allFolders) { _, enabled in MonitoredFolders.monitorAllFoldersEnabled = enabled }
            }
            if !allFolders {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(folders.folders) { folder in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(folder.name).font(.system(size: 12))
                                Text(folder.path).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Button(L10n.text("移除", "Remove")) { folders.removeFolder(folder) }.controlSize(.small)
                        }
                    }
                    Button(L10n.text("添加文件夹…", "Add Folder…")) { folders.addFolders() }
                    if let lastError = folders.lastError { Text(lastError).foregroundStyle(.red) }
                    if folders.folders.isEmpty { Text(L10n.text("添加文件夹后，右键菜单才会在其中出现。", "Add a folder so its context menu can show your actions.")).font(.system(size: 12)).foregroundStyle(.secondary) }
                }.padding(.vertical, 14)
            }
            DisclosureGroup(L10n.text("其他程序的右键菜单", "Other Apps’ Context Menus")) {
                ExtensionsManagementView()
            }.disclosureGroupStyle(PreferenceDisclosureStyle(icon: "puzzlepiece.extension", summary: L10n.text("管理其他 App 添加的菜单项", "Manage menu items added by other apps"))).padding(.top, 20)
            DisclosureGroup(L10n.text("更多偏好", "More Preferences")) {
                VStack(spacing: 0) {
                    PreferenceRow(title: L10n.text("显示菜单栏图标", "Show Menu Bar Icon"), icon: "menubar.rectangle") {
                        Toggle(L10n.text("显示菜单栏图标", "Show Menu Bar Icon"), isOn: Binding(get: { menuBarIcon }, set: { value in
                            let result = AppVisibilityCoordinator.setMenuBarIconVisible(value); menuBarIcon = result.showMenuBarIcon; dockIcon = result.showDockIcon
                        })).labelsHidden().toggleStyle(.switch)
                    }
                    PreferenceRow(title: L10n.text("显示 Dock 图标", "Show Dock Icon"), icon: "dock.rectangle") {
                        Toggle(L10n.text("显示 Dock 图标", "Show Dock Icon"), isOn: Binding(get: { dockIcon }, set: { value in
                            let result = AppVisibilityCoordinator.setDockIconVisible(value); menuBarIcon = result.showMenuBarIcon; dockIcon = result.showDockIcon
                        })).labelsHidden().toggleStyle(.switch)
                    }
                    PreferenceRow(title: L10n.text("操作完成通知", "Action Notifications"), icon: "bell") { Toggle(L10n.text("操作完成通知", "Action Notifications"), isOn: $showNotifications).labelsHidden().toggleStyle(.switch) }
                    PreferenceRow(title: L10n.text("在右键中显示设置入口", "Show Settings in Context Menu"), icon: "gearshape") { Toggle(L10n.text("在右键中显示设置入口", "Show Settings in Context Menu"), isOn: $showSettingsItem).labelsHidden().toggleStyle(.switch) }
                }
            }.disclosureGroupStyle(PreferenceDisclosureStyle(icon: "slider.horizontal.3", summary: L10n.text("菜单栏、Dock 与操作通知", "Menu bar, Dock, and action notifications")))
            AppUpdatePreferencesView().padding(.top, 20).id("software-update")
            brandFooter.padding(.top, 24)
        }
    }

    /// 品牌信息与开源鸣谢。鸣谢入口在版本号下方，整行可点，无折叠箭头。
    private var brandFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
                    Image(nsImage: icon).resizable().frame(width: 36, height: 36).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.text("妙右", "MiaoRight")).font(.system(size: 13, weight: .medium))
                    Text(L10n.text("版本 \(AppUpdateService.currentVersion)", "Version \(AppUpdateService.currentVersion)"))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            acknowledgementsToggle
            if showAcknowledgements {
                OpenSourceAcknowledgements()
                    .transition(.opacity)
            }
            Text(L10n.text("© 2026 legjs 与 MiaoRight 贡献者 · MIT License", "© 2026 legjs and MiaoRight contributors · MIT License"))
                .font(.system(size: 10)).foregroundStyle(.tertiary)
        }
    }

    private var acknowledgementsToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { showAcknowledgements.toggle() }
        } label: {
            Text("Open Source Acknowledgements")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(showAcknowledgements ? "Expanded" : "Collapsed")
    }

    private var systemPermissions: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.text("系统权限", "System Permissions"))
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if permissionsReady {
                    Label(L10n.text("全部已就绪", "All Set"), systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.green)
                }
            }
            .padding(.top, 4)

            PreferenceRow(title: L10n.text("Finder 右键菜单", "Finder Menu"), icon: "cursorarrow.click", detail: finderPermissionDetail) {
                finderPermissionControl
            }
            PreferenceRow(title: L10n.text("直接粘贴", "Direct Paste"), icon: "hand.raised", detail: accessibilityDetail) {
                permissionControl(for: .accessibility, granted: authorized)
            }
            if #available(macOS 15, *) {
                PreferenceRow(title: L10n.text("完整磁盘访问权限", "Full Disk Access"), icon: "lock.shield", detail: fullDiskAccessDetail) {
                    permissionControl(for: .fullDiskAccess, granted: fullDiskAccess)
                }
            }
        }
        .padding(.bottom, 14)
    }

    private var permissionsReady: Bool {
        guard status == .active, authorized else { return false }
        if #available(macOS 15, *) { return fullDiskAccess }
        return true
    }

    private var finderPermissionDetail: String {
        switch status {
        case .active:
            L10n.text("已授权，访达右键菜单可以直接使用。", "Authorized. The Finder menu is ready.")
        case .enabledNotRunning:
            L10n.text("已启用，点「重启访达」后就绪。", "Enabled. Reload Finder to finish.")
        case .disabled:
            L10n.text("必需。没有它，访达里不会出现妙右右键菜单。", "Required. Without it, the MiaoRight menu never appears in Finder.")
        case nil:
            L10n.text("正在检查…", "Checking…")
        }
    }

    @ViewBuilder
    private var finderPermissionControl: some View {
        switch status {
        case .active:
            grantedBadge
        case .enabledNotRunning:
            HStack(spacing: 8) {
                grantedBadge
                Button(L10n.text("重启访达", "Reload Finder")) { FinderControl.restartFinder() }
            }
        case .disabled, .none:
            Button(L10n.text("去授权…", "Authorize…")) { PermissionGuide.shared.show(focus: .finderExtension) }
        }
    }

    private var accessibilityDetail: String {
        if authorized { return L10n.text("已授权，可从剪贴板面板直接粘贴。", "Authorized. Paste directly from the clipboard panel.") }
        if accessibilityNeedsRestart { return L10n.text("已在系统中开启，重启妙右后生效。", "Enabled in System Settings; reopen MiaoRight to apply.") }
        return L10n.text("可选。未授权时先从面板复制，再按 ⌘V。", "Optional. Copy from the panel, then press ⌘V.")
    }

    private var fullDiskAccessDetail: String {
        fullDiskAccess
            ? L10n.text("已授权，访达操作不会再反复询问访问其他 App 的数据。", "Authorized. Finder actions no longer repeatedly ask for other apps’ data.")
            : L10n.text("可选。用于避免访达操作反复询问访问其他 App 的数据。", "Optional. Stops Finder actions from repeatedly asking for other apps’ data.")
    }

    private var grantedBadge: some View {
        Label(L10n.text("已授权", "Authorized"), systemImage: "checkmark.circle.fill")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.green)
            .labelStyle(.titleAndIcon)
            .fixedSize()
    }

    @ViewBuilder
    private func permissionControl(for permission: SystemPermission, granted: Bool) -> some View {
        if granted {
            grantedBadge
        } else if permission == .accessibility && accessibilityNeedsRestart {
            Button(L10n.text("重启妙右", "Reopen MiaoRight")) { PermissionGuide.shared.reopenApp() }
        } else {
            Button(L10n.text("去授权…", "Authorize…")) { PermissionGuide.shared.show(focus: permission) }
        }
    }

    @ViewBuilder
    private var setupChecklist: some View {
        if !isAtExpectedInstallLocation || !history.recordingEnabled {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.text("开始使用妙右", "Get MiaoRight Ready"))
                    .font(.system(size: 13, weight: .semibold))

                if !isAtExpectedInstallLocation {
                    setupStep(
                        icon: "folder.badge.gearshape",
                        title: L10n.text("把妙右放进“应用程序”", "Move MiaoRight to Applications"),
                        detail: L10n.text("请从「应用程序」文件夹启动妙右，以便访达加载扩展。", "Launch MiaoRight from Applications so Finder can load its extension."),
                        action: L10n.text("打开文件夹", "Open Folder")
                    ) { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true)) }
                }

                if !history.recordingEnabled {
                    setupStep(
                        icon: "doc.on.clipboard",
                        title: L10n.text("开启剪贴板历史", "Turn On Clipboard History"),
                        detail: L10n.text("开启后，按 ⇧⌘V 就能找回刚才复制的内容。", "Then press ⇧⌘V to find what you copied."),
                        action: L10n.text("立即开启", "Turn On")
                    ) { history.setRecordingEnabled(true) }
                }
            }
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.blue.opacity(0.18)))
            .padding(.bottom, 14)
        }
    }

    private var isAtExpectedInstallLocation: Bool {
        let path = Bundle.main.bundleURL.standardizedFileURL.path
        return path == "/Applications/MiaoRight.app" || path == "/Applications/MiaoRightDev.app"
    }

    private func setupStep(icon: String, title: String, detail: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(.blue).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(action, action: perform).controlSize(.small)
        }
    }
    private var loginDetail: String {
        switch loginState {
        case .requiresApproval: L10n.text("等待系统批准，批准后才会自动启动", "Waiting for approval before automatic launch")
        case .unavailable: L10n.text("系统尚未识别登录项，可尝试重新开启", "The login item is not registered; try enabling it again")
        default: L10n.text("登录这台 Mac 后自动启动妙右", "Start MiaoRight when you log in to this Mac")
        }
    }
    private func setLoginEnabled(_ enabled: Bool) {
        loginError = nil
        do { try AppPolicies.setLoginItemEnabled(enabled) }
        catch { loginError = L10n.text("无法更改登录启动：", "Could not change launch at login: ") + error.localizedDescription }
        loginState = AppPolicies.loginItemState()
    }
    private func refresh() async {
        authorized = AutoPaste.isAuthorized()
        accessibilityNeedsRestart = !authorized && !AppGroup.isIsolated
            && TCCAccessProbe.isGranted("kTCCServiceAccessibility") == true
        fullDiskAccess = TCCAccessProbe.isGranted("kTCCServiceSystemPolicyAllFiles") == true
        folders.refresh()
        loginState = AppPolicies.loginItemState()
        status = await Task.detached(priority: .utility) { ExtensionStatusService.checkStatus() }.value
    }

    private func changeCacheDirectory() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.message = L10n.text("选择新的记录位置。已有历史会保留在原位置。", "Choose a new history location. Existing history stays in its original location.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        AppGroup.standardDefaults.set(url.path, forKey: ClipboardStore.cacheDirKey)
        history.reloadStorage()
    }
}
