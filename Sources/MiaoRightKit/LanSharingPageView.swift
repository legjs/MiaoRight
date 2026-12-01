import AppKit
import MiaoRightShared
import SwiftUI

struct LanSharingPageView: View {
    @State private var store = LanSharingStore.shared
    @State private var presentation = LanSharingPresentation.shared
    @State private var pendingURLs: [URL] = []
    @State private var selectedGroup: UUID?
    @State private var accessTab = 0
    @State private var grantDraft: [UUID: LanShareGrant] = [:]
    @State private var permissionShareID: UUID?
    @State private var permissionError: String?
    @State private var userName = ""
    @State private var password = ""
    @State private var editingUser: UUID?
    @State private var savingUser = false
    @State private var newUserGroups: Set<UUID> = []
    @State private var portText = ""
    @State private var showingUserForm = false
    @State private var userFormError: String?
    @State private var removingUser: UUID?
    @State private var membershipUser: UUID?
    @State private var membershipDraft: Set<UUID> = []
    @State private var membershipError: String?
    @State private var groupName = ""
    @State private var groupMembers: Set<UUID> = []
    @State private var editingGroup: UUID?
    @State private var showingGroupForm = false
    @State private var groupFormError: String?
    @State private var removingGroup: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PreferenceHeader(title: L10n.text("局域网共享", "LAN Sharing"), subtitle: L10n.text("右键加入文件，在其他设备的浏览器中访问。", "Add files from Finder and open them in another device’s browser."))
                service
                if let message = presentation.resultMessage {
                    Label(message, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.green)
                        .padding(.vertical, 10).transition(.opacity)
                }
                if let error = store.error {
                    Label(error, systemImage: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 12)
                }
                if !pendingURLs.isEmpty { pendingItems.padding(.top, 20) }

                sectionHeader(L10n.text("共享项目", "Shared Items"), count: store.configuration.shares.count,
                              actionTitle: L10n.text("添加", "Add"), actionIcon: "plus", action: chooseItems)
                if store.configuration.shares.isEmpty {
                    Text(L10n.text("还没有共享。点击添加，或在访达右键选择「加入局域网共享」。", "No shared items yet. Add items here or choose Add to LAN Sharing in Finder."))
                        .font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 12)
                }
                if !store.configuration.shares.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(store.configuration.shares) { share in shareRow(share) }
                    }.background(.quaternary.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                sectionTitle(L10n.text("访问权限", "Access"))
                Picker(L10n.text("访问权限", "Access"), selection: $accessTab) {
                    Text(L10n.text("用户组", "Groups")).tag(0)
                    Text(L10n.text("用户", "Users")).tag(1)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 220).padding(.bottom, 12)
                if accessTab == 0 { groupsCard } else { usersCard }

                Text(L10n.text("共享映射原文件，不会复制或移动原件。上传和删除会改变共享目录中的内容；停止共享不会删除文件。", "Shares point to the original files. Uploads and deletions change the shared folder; stopping sharing never deletes files."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 24)
            }.padding(28).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .onAppear { store.refreshAddresses(); portText = String(store.configuration.port) }
    }

    private var service: some View {
        VStack(alignment: .leading, spacing: 0) {
            PreferenceRow(title: store.status, icon: store.isRunning ? "network" : "network.slash", detail: store.isRunning ? L10n.text("其他设备可以用下面的地址访问。", "Other devices can use the address below.") : L10n.text("关闭后其他设备无法访问。", "Other devices cannot connect while sharing is off.")) {
                if store.isStarting { ProgressView().controlSize(.small) }
                Button(store.isRunning || store.isStarting ? L10n.text("停止共享", "Stop Sharing") : L10n.text("开启共享", "Start Sharing")) {
                    if store.isRunning || store.isStarting {
                        store.stop()
                        perform { try store.update { $0.autoStart = false } }
                    } else {
                        store.start()
                        perform { try store.update { $0.autoStart = true } }
                    }
                }
            }
            if let ip = store.address {
                PreferenceRow(title: L10n.text("当前 IP", "Current IP"), icon: "number", detail: ip.absoluteString + "\n" + L10n.text("由路由器分配，可能变化；可在路由器中为这台 Mac 保留固定 IP。", "Assigned by the router and may change; reserve a fixed IP for this Mac in the router.")) {
                    HStack(spacing: 10) {
                        Button(L10n.text("复制", "Copy")) { copy(ip.absoluteString) }
                        Button(L10n.text("打开", "Open")) { if !AppGroup.isIsolated { NSWorkspace.shared.open(ip) } }.disabled(!store.isRunning)
                    }.buttonStyle(.borderless).font(.system(size: 12))
                }
            } else {
                PreferenceRow(title: L10n.text("当前 IP", "Current IP"), icon: "number", detail: L10n.text("没有可用的局域网地址。请连接 Wi‑Fi 或以太网。", "No LAN address available. Connect to Wi‑Fi or Ethernet.")) { EmptyView() }
            }
            PreferenceRow(title: L10n.text("启动时自动开启", "Start on Launch"), icon: "power",
                          detail: L10n.text("打开妙右时恢复上次的共享状态。", "Resume sharing when MiaoRight opens.")) {
                Toggle(L10n.text("启动时自动开启", "Start on Launch"), isOn: Binding(
                    get: { store.configuration.autoStart },
                    set: { value in perform { try store.update { $0.autoStart = value } } }
                )).labelsHidden().toggleStyle(.switch)
            }
            PreferenceRow(title: L10n.text("共享网络", "Network"), icon: "wifi", detail: L10n.text("仅监听所选局域网地址。断开网络时暂停共享，地址变化时自动切换。", "Listen only on this address. Sharing pauses if the network disconnects and follows the same interface when its address changes.")) {
                Picker(L10n.text("共享网络", "Network"), selection: Binding(get: { store.selectedIP }, set: { value in perform { try store.update { $0.bindIP = value } } })) {
                    if store.addresses.isEmpty {
                        Text(L10n.text("没有可用的局域网地址", "No LAN Address Available")).tag("")
                    }
                    ForEach(store.addresses) { address in Text(address.title).tag(address.address) }
                }.labelsHidden().frame(maxWidth: 225).disabled(store.addresses.isEmpty)
            }
            PreferenceRow(title: L10n.text("端口", "Port"), icon: "point.3.connected.trianglepath.dotted") {
                HStack(spacing: 8) {
                    TextField("8787", text: $portText).textFieldStyle(.roundedBorder).frame(width: 70).accessibilityLabel(L10n.text("共享端口", "Sharing Port"))
                    Button(L10n.text("应用", "Apply")) {
                        guard let port = UInt16(portText), port >= 1024 else { store.error = L10n.text("请输入 1024–65535 之间的端口。", "Enter a port from 1024 to 65535."); return }
                        perform { try store.update { $0.port = port } }
                    }.disabled(portText == String(store.configuration.port))
                }
            }
            Text(L10n.text("HTTP 传输未加密，仅用于可信局域网，请勿重复使用重要账号的密码。更改设置或权限会断开当前连接。", "HTTP is not encrypted. Use a trusted LAN and a unique password. Changing settings or permissions disconnects current sessions."))
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
        }
    }

    private var pendingItems: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("准备共享", "Ready to Share")).font(.system(size: 13, weight: .semibold))
            ForEach(pendingURLs, id: \.path) { url in
                Label(url.lastPathComponent, systemImage: url.hasDirectoryPath ? "folder" : "doc").font(.system(size: 12)).lineLimit(2)
            }
            Picker(L10n.text("授权给用户组", "Grant to Group"), selection: $selectedGroup) {
                Text(L10n.text("仅按项目权限设置", "Use Item Permissions Only")).tag(UUID?.none)
                ForEach(store.configuration.groups) { Text($0.name).tag(Optional($0.id)) }
            }.frame(maxWidth: 320)
            Text(L10n.text("新项目默认允许匿名读取；可随时在项目权限中关闭。", "New items allow anonymous reading by default. Turn it off in the item’s permissions."))
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Button(L10n.text("加入共享", "Add to Sharing")) {
                    do {
                        try store.add(pendingURLs, groupID: selectedGroup)
                        presentation.showResult(L10n.text("已加入局域网共享：\(pendingURLs.count) 项", "Added to LAN Sharing: \(pendingURLs.count)"))
                        pendingURLs = []
                        selectedGroup = nil
                    } catch {
                        store.error = error.localizedDescription
                    }
                }.buttonStyle(.borderedProminent)
                Button(L10n.text("取消", "Cancel")) { pendingURLs = []; selectedGroup = nil }
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
    }

    private var groupsCard: some View {
        accessCard {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.text("用户组", "Groups")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { prepareGroupForm() } label: { Label(L10n.text("新建用户组", "New Group"), systemImage: "plus") }
                    .buttonStyle(.borderless).font(.system(size: 12, weight: .medium))
                    .popover(isPresented: Binding(get: { showingGroupForm && editingGroup == nil }, set: { if !$0 && editingGroup == nil { showingGroupForm = false } })) { groupForm }
            }
            Text(L10n.text("共享项目按用户组授权。先在组里放好账号，再到共享项目右侧的权限图标中选择这个组。", "Shares are granted to groups. Put accounts in a group, then choose the group from a shared item’s permissions icon."))
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 4).padding(.bottom, 6)
            ForEach(store.configuration.groups) { group in groupRow(group) }
            if store.configuration.groups.isEmpty {
                Text(L10n.text("还没有用户组。先创建一个，再把用户加进去。", "No groups yet. Create one, then add users to it.")).font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 8)
            }
        }
    }

    private var usersCard: some View {
        accessCard {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.text("用户", "Users")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { prepareUserForm() } label: { Label(L10n.text("新建用户", "New User"), systemImage: "plus") }
                    .buttonStyle(.borderless).font(.system(size: 12, weight: .medium))
                    .popover(isPresented: Binding(get: { showingUserForm && editingUser == nil }, set: { if !$0 && editingUser == nil { showingUserForm = false; password = "" } })) { userForm() }
            }
            Text(L10n.text("用户用来登录网页。密码至少 8 个字符；加入用户组后才会获得该组的共享权限。", "Accounts sign in to the web page. Passwords need at least 8 characters; access comes from group membership."))
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 4).padding(.bottom, 6)
            ForEach(store.configuration.users) { user in userRow(user) }
            if store.configuration.users.isEmpty {
                Text(L10n.text("还没有用户。创建后可以登录网页。", "No users yet. Create one to sign in to the web page.")).font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 8)
            }
        }
    }

    private func accessCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4, content: content)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
    }

    private func shareRow(_ share: LanSharedItem) -> some View {
        let base = !share.isAvailable
            ? L10n.text("原位置不可用", "Original location unavailable")
            : (share.enabled ? share.path : L10n.text("已暂停", "Paused") + " · " + share.path)
        var access: [String] = []
        if share.grants.contains(where: { $0.principalID == LanShareGrant.anonymousUserID && $0.read }) {
            access.append(L10n.text("匿名访客", "Anonymous"))
        }
        access += store.configuration.groups.filter { group in share.grants.contains { $0.principalID == group.id && $0.read } }.map(\.name)
        let detail = access.isEmpty ? base : base + "\n" + L10n.text("可访问：", "Access: ") + access.joined(separator: L10n.text("、", ", "))
        return PreferenceRow(title: share.name, icon: share.isDirectory ? "folder" : "doc", detail: detail) {
            HStack(spacing: 10) {
                iconButton(share.enabled ? L10n.text("暂停共享", "Pause Sharing") : L10n.text("恢复共享", "Resume Sharing"),
                           icon: share.enabled ? "pause.circle" : "play.circle") {
                    perform {
                        try store.update { config in
                            if let index = config.shares.firstIndex(where: { $0.id == share.id }) {
                                config.shares[index].enabled.toggle()
                            }
                        }
                    }
                }.disabled(!share.isAvailable && !share.enabled)
                iconButton(L10n.text("设置权限", "Set Permissions"), icon: "person.2") {
                    openPermissions(for: share)
                }
                .popover(isPresented: presentationBinding($permissionShareID, id: share.id)) {
                    permissionPanel(share: share)
                }
                iconButton(L10n.text("复制链接", "Copy Link"), icon: "link") {
                    if let address = store.address { copy(address.absoluteString + "#/" + share.id.uuidString + "/") }
                }.disabled(!store.isRunning || !share.enabled || !share.isAvailable)
                iconButton(L10n.text("移除共享", "Remove Share"), icon: "minus.circle") {
                    perform { try store.update { $0.shares.removeAll { $0.id == share.id } } }
                }
            }.buttonStyle(.borderless)
        }
    }

    private func iconButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).labelStyle(.iconOnly).frame(minWidth: 22, minHeight: 22)
        }.help(title).accessibilityLabel(title)
    }

    private func presentationBinding(_ selection: Binding<UUID?>, id: UUID) -> Binding<Bool> {
        Binding(get: { selection.wrappedValue == id }, set: { shown in
            if !shown && selection.wrappedValue == id { selection.wrappedValue = nil }
        })
    }

    private func openPermissions(for share: LanSharedItem) {
        grantDraft = Dictionary(uniqueKeysWithValues: share.grants.map { ($0.principalID, $0) })
        permissionError = nil
        permissionShareID = share.id
    }

    private func permissionPanel(share: LanSharedItem) -> some View {
        let groups = store.configuration.groups
        return VStack(alignment: .leading, spacing: 12) {
            Text(share.name).font(.headline).lineLimit(1)
            Text(L10n.text("先允许读取，才能设置上传、覆盖和删除。匿名访客和用户组分别生效；保存后共享会重启，网页需要使用相应用户重新登录。", "Allow reading before upload, overwrite, or delete can be enabled. Anonymous visitors and groups apply separately; saving restarts sharing, so sign in again with the matching account."))
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        Color.clear.frame(width: 120, height: 1)
                        permissionHeader(L10n.text("读取", "Read"))
                        permissionHeader(L10n.text("上传", "Upload"))
                        permissionHeader(L10n.text("覆盖", "Overwrite"))
                        permissionHeader(L10n.text("删除", "Delete"))
                    }
                    permissionRow(share: share, principalID: LanShareGrant.anonymousUserID, name: L10n.text("匿名访客", "Anonymous"), enabled: true)
                    ForEach(groups) { group in
                        permissionRow(share: share, principalID: group.id, name: group.name,
                                      enabled: group.userIDs.contains(where: { id in store.configuration.users.contains { $0.id == id && $0.enabled } }))
                    }
                }
                if groups.isEmpty {
                    Text(L10n.text("还没有用户组。保存后仍可以只允许匿名访问；用户组可在页面下方创建。", "No groups yet. You can still allow anonymous access; create groups below."))
                        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 10)
                }
            }.frame(idealHeight: 160, maxHeight: 260)
            if let permissionError { Text(permissionError).foregroundStyle(.red).font(.caption) }
            HStack {
                Button(L10n.text("取消", "Cancel")) { permissionShareID = nil }
                Spacer()
                Button(L10n.text("保存权限", "Save Permissions")) { savePermissions(shareID: share.id) }
                    .buttonStyle(.borderedProminent)
            }
        }.padding(16).frame(width: 440)
    }

    private func permissionHeader(_ title: String) -> some View {
        Text(title).font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    private func permissionRow(share: LanSharedItem, principalID: UUID, name: String, enabled: Bool) -> some View {
        let read = grantDraft[principalID]?.read ?? false
        GridRow {
            Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                .frame(width: 120, alignment: .leading).help(name)
            permissionToggle(name: name, action: L10n.text("读取", "Read"), isOn: draftBinding(principalID, \.read), enabled: enabled)
            permissionToggle(name: name, action: L10n.text("上传", "Upload"), isOn: draftBinding(principalID, \.upload), enabled: enabled && share.isDirectory && read)
            permissionToggle(name: name, action: L10n.text("覆盖", "Overwrite"), isOn: draftBinding(principalID, \.overwrite), enabled: enabled && share.isDirectory && read)
            permissionToggle(name: name, action: L10n.text("删除", "Delete"), isOn: draftBinding(principalID, \.delete), enabled: enabled && share.isDirectory && read)
        }
    }

    private func permissionToggle(name: String, action: String, isOn: Binding<Bool>, enabled: Bool) -> some View {
        Toggle(action, isOn: isOn).toggleStyle(.checkbox).labelsHidden()
            .frame(maxWidth: .infinity).disabled(!enabled)
            .accessibilityLabel("\(name) \(action)")
    }

    private func draftBinding(_ principalID: UUID, _ keyPath: WritableKeyPath<LanShareGrant, Bool>) -> Binding<Bool> {
        Binding(get: { grantDraft[principalID]?[keyPath: keyPath] ?? false }, set: { value in
            var grant = grantDraft[principalID] ?? LanShareGrant(principalID: principalID)
            grant[keyPath: keyPath] = value
            if keyPath == \.read && !value { grant.upload = false; grant.overwrite = false; grant.delete = false }
            if keyPath == \.upload && !value { grant.overwrite = false }
            grantDraft[principalID] = grant
        })
    }

    private func savePermissions(shareID: UUID) {
        let knownPrincipals = Set(store.configuration.groups.map(\.id) + [LanShareGrant.anonymousUserID])
        var grants = grantDraft.values.filter { $0.read && knownPrincipals.contains($0.principalID) }.map { grant -> LanShareGrant in
            var grant = grant
            if !grant.upload { grant.overwrite = false }
            return grant
        }
        grants.sort { $0.principalID.uuidString < $1.principalID.uuidString }
        do {
            try store.update { config in
                guard let index = config.shares.firstIndex(where: { $0.id == shareID }) else { return }
                config.shares[index].grants = grants
            }
            permissionShareID = nil
            store.error = nil
            presentation.showResult(L10n.text("权限已保存，网页需要重新登录。", "Permissions saved. Sign in again on the web page."))
        } catch {
            permissionError = error.localizedDescription
        }
    }

    private func groupRow(_ group: LanShareGroup) -> some View {
        let members = group.userIDs.compactMap { id in store.configuration.users.first { $0.id == id }?.name }
        return PreferenceRow(title: group.name, icon: "person.3",
                             detail: members.isEmpty ? L10n.text("还没有成员", "No members yet") : members.joined(separator: L10n.text("、", ", "))) {
            HStack(spacing: 10) {
                Button(L10n.text("编辑", "Edit")) { prepareGroupForm(for: group) }
                    .popover(isPresented: Binding(get: { showingGroupForm && editingGroup == group.id }, set: {
                        if !$0 && editingGroup == group.id { showingGroupForm = false }
                    })) { groupForm }
                iconButton(L10n.text("删除用户组", "Delete Group"), icon: "trash") { removingGroup = group.id }
                    .popover(isPresented: presentationBinding($removingGroup, id: group.id)) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(L10n.text("删除 \(group.name)？", "Delete \(group.name)?")).font(.headline)
                            Text(L10n.text("该组在所有共享项目中的权限都会被撤销，账号本身会保留。", "This group loses access to every shared item. The accounts remain."))
                            Button(L10n.text("确认删除", "Delete Group"), role: .destructive) {
                                perform { try store.removeGroup(group.id); removingGroup = nil }
                            }
                        }.padding(16).frame(width: 300)
                    }
            }.buttonStyle(.borderless)
        }
    }

    private func userRow(_ user: LanShareUser) -> some View {
        let groups = store.groups(for: user.id).map(\.name)
        let membership = groups.isEmpty ? L10n.text("未加入用户组", "Not in a group") : groups.joined(separator: L10n.text("、", ", "))
        let detail = (user.enabled ? L10n.text("可登录", "Can Sign In") : L10n.text("已停用", "Disabled")) + " · " + membership
        return PreferenceRow(title: user.name, icon: "person", detail: detail) {
            HStack(spacing: 10) {
                Button(L10n.text("用户组", "Groups")) { prepareMembership(for: user) }
                    .popover(isPresented: presentationBinding($membershipUser, id: user.id)) { membershipPanel(for: user) }
                iconButton(L10n.text("重设密码", "Reset Password"), icon: "key") { prepareUserForm(for: user) }
                    .popover(isPresented: Binding(get: { showingUserForm && editingUser == user.id }, set: {
                        if !$0 && editingUser == user.id { showingUserForm = false; password = "" }
                    })) { passwordForm(for: user) }
                iconButton(user.enabled ? L10n.text("停用账号", "Disable Account") : L10n.text("启用账号", "Enable Account"),
                           icon: user.enabled ? "pause.circle" : "play.circle") {
                    perform {
                        try store.update { config in
                            if let index = config.users.firstIndex(where: { $0.id == user.id }) { config.users[index].enabled.toggle() }
                        }
                    }
                }
                iconButton(L10n.text("移除用户", "Remove User"), icon: "person.crop.circle.badge.minus") { removingUser = user.id }
                    .popover(isPresented: presentationBinding($removingUser, id: user.id)) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(L10n.text("移除 \(user.name)？", "Remove \(user.name)?")).font(.headline)
                            Text(L10n.text("此用户的全部访问权将被撤销，并会从所有用户组中移除。", "This user loses all access and is removed from every group."))
                            Button(L10n.text("确认移除", "Remove User"), role: .destructive) {
                                perform {
                                    try store.update { config in
                                        config.users.removeAll { $0.id == user.id }
                                        for index in config.groups.indices { config.groups[index].userIDs.removeAll { $0 == user.id } }
                                    }
                                    removingUser = nil
                                }
                            }
                        }.padding(16).frame(width: 300)
                    }
            }.buttonStyle(.borderless)
        }
    }

    private func prepareMembership(for user: LanShareUser) {
        membershipDraft = Set(store.groups(for: user.id).map(\.id))
        membershipError = nil
        membershipUser = user.id
    }

    private func membershipPanel(for user: LanShareUser) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("\(user.name) 的用户组", "Groups for \(user.name)")).font(.headline).lineLimit(1)
            if store.configuration.groups.isEmpty {
                Text(L10n.text("还没有用户组。请先到「用户组」里创建一个。", "No groups yet. Create one under Groups first.")).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.configuration.groups) { group in
                        Toggle(group.name, isOn: Binding(get: { membershipDraft.contains(group.id) }, set: { joined in
                            if joined { membershipDraft.insert(group.id) } else { membershipDraft.remove(group.id) }
                        })).toggleStyle(.checkbox).font(.system(size: 12))
                    }
                }
            }.frame(maxHeight: 180)
            if let membershipError { Text(membershipError).foregroundStyle(.red).font(.caption) }
            HStack {
                Button(L10n.text("取消", "Cancel")) { membershipUser = nil }
                Spacer()
                Button(L10n.text("保存", "Save")) {
                    do {
                        try store.update { config in
                            guard config.users.contains(where: { $0.id == user.id }) else { return }
                            for index in config.groups.indices {
                                config.groups[index].userIDs.removeAll { $0 == user.id }
                                if membershipDraft.contains(config.groups[index].id) { config.groups[index].userIDs.append(user.id) }
                            }
                        }
                        membershipUser = nil
                        store.error = nil
                    } catch {
                        membershipError = error.localizedDescription
                    }
                }.buttonStyle(.borderedProminent)
            }
        }.padding(16).frame(width: 300)
    }

    private func prepareUserForm(for user: LanShareUser? = nil) {
        editingUser = user?.id
        userName = user?.name ?? ""
        password = ""
        newUserGroups = []
        userFormError = nil
        showingUserForm = true
    }

    private var passwordHint: (text: String, valid: Bool) {
        if password.isEmpty { return (L10n.text("至少 8 个字符，最多 256 字节", "At least 8 characters, up to 256 bytes"), false) }
        if password.count < 8 { return (L10n.text("还需 \(8 - password.count) 个字符", "\(8 - password.count) more characters needed"), false) }
        if password.utf8.count > 256 { return (L10n.text("密码过长，最多 256 字节", "Too long. Use at most 256 bytes."), false) }
        return (L10n.text("密码长度符合要求", "Password length is valid"), true)
    }

    private func passwordField() -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SecureField(L10n.text("密码", "Password"), text: $password).textFieldStyle(.roundedBorder)
            Text(passwordHint.text).font(.system(size: 11)).foregroundStyle(passwordHint.valid ? .green : .secondary)
        }
    }

    private func userForm() -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("新建用户", "New User")).font(.system(size: 13, weight: .semibold))
            TextField(L10n.text("用户名", "Username"), text: $userName).textFieldStyle(.roundedBorder)
            passwordField()
            if !store.configuration.groups.isEmpty {
                Text(L10n.text("加入用户组", "Add to Groups")).font(.system(size: 12, weight: .medium))
                ForEach(store.configuration.groups) { group in
                    Toggle(group.name, isOn: Binding(get: { newUserGroups.contains(group.id) }, set: { joined in
                        if joined { newUserGroups.insert(group.id) } else { newUserGroups.remove(group.id) }
                    })).toggleStyle(.checkbox).font(.system(size: 12))
                }
            } else {
                Text(L10n.text("创建后可在「用户组」中建立分组并加入。", "After creating, add this user to a group under Groups.")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let userFormError { Text(userFormError).foregroundStyle(.red).font(.caption) }
            HStack(spacing: 10) {
                Button(L10n.text("创建用户", "Create User")) { createUser() }
                    .disabled(savingUser || userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !passwordHint.valid)
                if savingUser { ProgressView().controlSize(.small) }
                Button(L10n.text("取消", "Cancel")) { showingUserForm = false; password = "" }.disabled(savingUser)
            }
        }.padding(16).frame(width: 320)
    }

    private func createUser() {
        savingUser = true
        userFormError = nil
        let (name, secret, groups) = (userName, password, Array(newUserGroups))
        Task {
            do {
                try await store.saveUser(name: name, password: secret, groupIDs: groups)
                showingUserForm = false
                password = ""
                newUserGroups = []
                presentation.showResult(L10n.text("用户已创建", "User created"))
            } catch {
                userFormError = error.localizedDescription
            }
            savingUser = false
        }
    }

    private func passwordForm(for user: LanShareUser) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("重设密码", "Reset Password")).font(.system(size: 13, weight: .semibold))
            Text(user.name).font(.system(size: 12)).foregroundStyle(.secondary)
            passwordField()
            if let userFormError { Text(userFormError).foregroundStyle(.red).font(.caption) }
            HStack(spacing: 10) {
                Button(L10n.text("保存新密码", "Save Password")) {
                    savingUser = true
                    userFormError = nil
                    let secret = password
                    Task {
                        do {
                            try await store.saveUser(name: user.name, password: secret, replacing: user.id)
                            showingUserForm = false
                            password = ""
                            presentation.showResult(L10n.text("密码已更新", "Password updated"))
                        } catch {
                            userFormError = error.localizedDescription
                        }
                        savingUser = false
                    }
                }.disabled(savingUser || !passwordHint.valid)
                if savingUser { ProgressView().controlSize(.small) }
                Button(L10n.text("取消", "Cancel")) { showingUserForm = false; password = "" }.disabled(savingUser)
            }
        }.padding(16).frame(width: 320)
    }

    private func prepareGroupForm(for group: LanShareGroup? = nil) {
        editingGroup = group?.id
        groupName = group?.name ?? ""
        groupMembers = Set(group?.userIDs ?? [])
        groupFormError = nil
        showingGroupForm = true
    }

    private var groupForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(editingGroup == nil ? L10n.text("新建用户组", "New Group") : L10n.text("编辑用户组", "Edit Group")).font(.system(size: 13, weight: .semibold))
            TextField(L10n.text("用户组名称", "Group Name"), text: $groupName).textFieldStyle(.roundedBorder)
            Text(L10n.text("勾选成员", "Members")).font(.system(size: 12, weight: .medium))
            if store.configuration.users.isEmpty {
                Text(L10n.text("还没有用户。先到「用户」里创建账号。", "No users yet. Create an account under Users first.")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.configuration.users) { user in
                        Toggle(user.name, isOn: Binding(get: { groupMembers.contains(user.id) }, set: { joined in
                            if joined { groupMembers.insert(user.id) } else { groupMembers.remove(user.id) }
                        })).toggleStyle(.checkbox).font(.system(size: 12))
                    }
                }
            }.frame(maxHeight: 180)
            if let groupFormError { Text(groupFormError).foregroundStyle(.red).font(.caption) }
            HStack(spacing: 10) {
                Button(editingGroup == nil ? L10n.text("创建用户组", "Create Group") : L10n.text("保存", "Save")) {
                    do {
                        try store.saveGroup(name: groupName, userIDs: groupMembers, replacing: editingGroup)
                        store.error = nil
                        showingGroupForm = false
                        presentation.showResult(editingGroup == nil ? L10n.text("用户组已创建", "Group created") : L10n.text("用户组已保存", "Group saved"))
                    } catch {
                        groupFormError = error.localizedDescription
                    }
                }.disabled(groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.text("取消", "Cancel")) { showingGroupForm = false }
            }
        }.padding(16).frame(width: 310)
    }

    private func sectionTitle(_ title: String) -> some View { Text(title).font(.system(size: 13, weight: .semibold)).padding(.top, 26).padding(.bottom, 8) }

    private func sectionHeader(_ title: String, count: Int, actionTitle: String, actionIcon: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            if count > 0 { Text("\(count)").font(.system(size: 11)).foregroundStyle(.secondary) }
            Spacer()
            Button(action: action) { Label(actionTitle, systemImage: actionIcon) }
                .buttonStyle(.borderless).font(.system(size: 12, weight: .medium))
        }.padding(.top, 26).padding(.bottom, 8)
    }
    private func perform(_ action: () throws -> Void) { do { try action(); store.error = nil } catch { store.error = error.localizedDescription } }
    private func copy(_ value: String) { guard !AppGroup.isIsolated else { return }; NSPasteboard.general.clearContents(); NSPasteboard.general.setString(value, forType: .string) }
    private func chooseItems() {
        guard !AppGroup.isIsolated else { return }
        let panel = NSOpenPanel(); panel.canChooseFiles = true; panel.canChooseDirectories = true; panel.allowsMultipleSelection = true
        panel.prompt = L10n.text("选择", "Choose")
        if panel.runModal() == .OK { pendingURLs = panel.urls }
    }
}
