import AppKit
import Darwin
import Foundation
import MiaoRightShared
import Network
import Observation

struct LanNetworkAddress: Identifiable, Equatable {
    let interface: String
    let address: String
    var id: String { address }
    var title: String { interface + " · " + address }
}

@MainActor @Observable
final class LanSharingPresentation {
    static let shared = LanSharingPresentation()
    var showRequested = false
    var resultMessage: String?

    func addFromFinder(_ urls: [URL]) {
        let store = LanSharingStore.shared
        store.error = nil
        let before = store.configuration.shares.count
        do {
            try store.add(urls, groupID: nil)
            let added = store.configuration.shares.count - before
            showResult(added > 0
                ? L10n.text("已加入局域网共享：\(added) 项", "Added to LAN Sharing: \(added)")
                : L10n.text("所选项目已经在共享中", "The selected items are already shared"))
        } catch {
            store.error = error.localizedDescription
        }
        showRequested = true
        if !AppGroup.isIsolated { WindowActionStorage.shared.showMainWindow() }
    }

    func showResult(_ message: String) {
        resultMessage = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard self?.resultMessage == message else { return }
            self?.resultMessage = nil
        }
    }
}

@MainActor @Observable
final class LanSharingStore {
    static let shared = LanSharingStore()
    private(set) var configuration = LanSharingConfiguration()
    private(set) var isRunning = false
    private(set) var isStarting = false
    private(set) var addresses: [LanNetworkAddress] = []
    var error: String?
    @ObservationIgnored private let configurationURL: URL
    @ObservationIgnored private var loadFailed = false
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var retired: Process?
    @ObservationIgnored private var input: FileHandle?
    @ObservationIgnored private var output: FileHandle?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var launchTask: Task<Void, Never>?
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var listeningIP: String?
    @ObservationIgnored private var pendingInterface: String?
    @ObservationIgnored private var networkCheckTask: Task<Void, Never>?
    @ObservationIgnored private var resumeAfterSleep = false

    var selectedIP: String {
        if addresses.contains(where: { $0.address == configuration.bindIP }) { return configuration.bindIP }
        return addresses.first?.address ?? ""
    }

    var address: URL? {
        guard !selectedIP.isEmpty else { return nil }
        return URL(string: "http://\(selectedIP):\(configuration.port)/")
    }

    var status: String {
        if isStarting { return L10n.text("正在启动…", "Starting…") }
        return isRunning ? L10n.text("正在共享", "Sharing") : L10n.text("已停止", "Stopped")
    }

    init(configurationURL: URL? = nil) {
        self.configurationURL = configurationURL ?? AppGroup.containerURLWithFallback.appendingPathComponent("LanSharing/configuration.json")
        if FileManager.default.fileExists(atPath: self.configurationURL.path) {
            do {
                let config = try JSONDecoder().decode(LanSharingConfiguration.self, from: Data(contentsOf: self.configurationURL))
                guard (1...2).contains(config.version) else { throw LanSharingError.message("Unsupported version") }
                configuration = config
            } catch {
                loadFailed = true
                self.error = L10n.text("共享配置无法读取，原配置已保留。请恢复配置后再操作。", "Sharing settings could not be read. The original file was kept. Restore it before making changes.")
            }
        }
        if configurationURL == nil {
            publishFinderIndex()
            if configuration.autoStart, !AppGroup.isIsolated {
                Task { @MainActor [weak self] in
                    self?.start()
                }
            }
        }
        refreshAddresses()
        guard !AppGroup.isIsolated else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in Task { @MainActor in self?.networkChanged() } }
        monitor.start(queue: DispatchQueue(label: "com.miaoright.lan-network"))
        self.monitor = monitor
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.resumeAfterSleep = self.isRunning || self.isStarting
                self.stop()
            }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.resumeAfterSleep else { return }
                self.resumeAfterSleep = false
                self.refreshAddresses()
                self.start()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        })
    }

    /// 地址枚举是同步系统调用，切页时从后台线程调用这里，再回主线程应用。
    nonisolated static func snapshotAddresses() -> [LanNetworkAddress] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var list: [LanNetworkAddress] = []
        var cursor = head
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            guard let sockaddr = current.pointee.ifa_addr, sockaddr.pointee.sa_family == UInt8(AF_INET),
                  current.pointee.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            let name = String(cString: current.pointee.ifa_name)
            guard name.hasPrefix("en"), current.pointee.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sockaddr, socklen_t(sockaddr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let address = String(cString: host)
            guard !address.hasPrefix("127."), address != "0.0.0.0" else { continue }
            if !list.contains(where: { $0.address == address }) { list.append(.init(interface: name, address: address)) }
        }
        return list.sorted { ($0.interface, $0.address) < ($1.interface, $1.address) }
    }

    func applyAddresses(_ list: [LanNetworkAddress]) {
        addresses = list
    }

    func refreshAddresses() {
        addresses = Self.snapshotAddresses()
    }

    private func networkChanged() {
        let previousInterface = addresses.first { $0.address == listeningIP }?.interface ?? pendingInterface
        refreshAddresses()
        guard isRunning || isStarting || pendingInterface != nil else { return }
        if let listeningIP, addresses.contains(where: { $0.address == listeningIP }) {
            pendingInterface = nil
            return
        }
        if let previousInterface, let next = addresses.first(where: { $0.interface == previousInterface }) {
            stop()
            do {
                try update { $0.bindIP = next.address }
                pendingInterface = nil
                error = nil
                start()
                LanSharingPresentation.shared.showResult(L10n.text("网络地址已变化，已切换到 \(next.address)", "Network address changed. Now sharing on \(next.address)"))
            } catch {
                pendingInterface = nil
                self.error = error.localizedDescription
            }
        } else {
            stop()
            pendingInterface = previousInterface
            error = L10n.text("共享网络已断开。网络恢复后会自动继续共享。", "The sharing network disconnected. Sharing resumes automatically when it returns.")
        }
    }

    func update(_ change: (inout LanSharingConfiguration) throws -> Void) throws {
        guard !loadFailed else { throw LanSharingError.message(error ?? L10n.text("配置不可用。", "Settings unavailable.")) }
        var candidate = configuration
        try change(&candidate)
        let parent = configurationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(candidate).write(to: configurationURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configurationURL.path)
        let restart = isRunning || isStarting
        if restart { stop() }
        configuration = candidate
        publishFinderIndex()
        if restart { start() } // New process discards sessions and terminates old transfers.
    }

    private func publishFinderIndex() {
        let sharedSettings = AppGroup.containerURLWithFallback.appendingPathComponent("LanSharing/configuration.json")
        guard configurationURL == sharedSettings else { return }
        LanSharingIndex.publish(configuration.shares.map(\.path))
    }

    func add(_ urls: [URL], groupID: UUID?) throws {
        let protected = AppGroup.containerURLWithFallback.resolvingSymlinksInPath().standardizedFileURL.path
        var items: [LanSharedItem] = []
        for url in urls {
            let path = LanSharingIndex.path(for: url)
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path),
                  !["/", "/System", "/Library", "/Applications", "/private", "/Users", NSHomeDirectory()].contains(path),
                  path != protected, !path.hasPrefix(protected + "/"), !protected.hasPrefix(path + "/") else {
                throw LanSharingError.message(L10n.text("请选择具体的普通文件或文件夹，不能共享系统位置或妙右私有数据。", "Choose a specific regular file or folder. System locations and MiaoRight private data cannot be shared."))
            }
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
            guard values.isRegularFile == true || values.isDirectory == true else { throw LanSharingError.message(L10n.text("此类型不能共享。", "This item type cannot be shared.")) }
            guard !configuration.shares.contains(where: { $0.path == path }), !items.contains(where: { $0.path == path }) else { continue }
            var grants = [LanShareGrant(principalID: LanShareGrant.anonymousUserID, read: true)]
            if let groupID, configuration.groups.contains(where: { $0.id == groupID }) {
                grants.append(LanShareGrant(principalID: groupID, read: true))
            }
            items.append(LanSharedItem(name: url.lastPathComponent, path: path, grants: grants))
        }
        guard !items.isEmpty else { return }
        try update { $0.shares += items }
    }

    func saveGrant(_ grant: LanShareGrant, shareID: UUID) throws {
        try update { config in
            guard let index = config.shares.firstIndex(where: { $0.id == shareID }) else { return }
            var grant = grant
            if !grant.read { grant.upload = false; grant.overwrite = false; grant.delete = false }
            if !grant.upload { grant.overwrite = false }
            config.shares[index].grants.removeAll { $0.principalID == grant.principalID }
            if grant.read { config.shares[index].grants.append(grant) }
        }
    }

    func saveUser(name: String, password: String, replacing id: UUID? = nil, groupIDs: [UUID]? = nil) async throws {
        let user = try await Task.detached(priority: .userInitiated) { try LanShareUser.create(name: name, password: password, id: id ?? UUID()) }.value
        guard !configuration.users.contains(where: { $0.name.lowercased() == user.name.lowercased() && $0.id != user.id }) else {
            throw LanSharingError.message(L10n.text("用户名已存在。", "This username already exists."))
        }
        try update { config in
            if let index = config.users.firstIndex(where: { $0.id == user.id }) {
                config.users[index].salt = user.salt
                config.users[index].passwordHash = user.passwordHash
            } else if id == nil {
                config.users.append(user)
            } else {
                throw LanSharingError.message(L10n.text("该用户已移除。", "This user was removed."))
            }
            if let groupIDs {
                for index in config.groups.indices {
                    config.groups[index].userIDs.removeAll { $0 == user.id }
                    if groupIDs.contains(config.groups[index].id) { config.groups[index].userIDs.append(user.id) }
                }
            }
        }
    }

    func saveGroup(name: String, userIDs: Set<UUID>, replacing id: UUID? = nil) throws {
        guard !configuration.groups.contains(where: { $0.name.lowercased() == name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() && $0.id != id }) else {
            throw LanSharingError.message(L10n.text("用户组名称已存在。", "This group name already exists."))
        }
        let knownUsers = Set(configuration.users.map(\.id))
        let group = try LanShareGroup.create(name: name, userIDs: userIDs.intersection(knownUsers).sorted { $0.uuidString < $1.uuidString }, id: id ?? UUID())
        try update { config in
            if let index = config.groups.firstIndex(where: { $0.id == group.id }) { config.groups[index] = group }
            else if id == nil { config.groups.append(group) }
            else { throw LanSharingError.message(L10n.text("该用户组已移除。", "This group was removed.")) }
        }
    }

    func removeGroup(_ id: UUID) throws {
        try update { config in
            config.groups.removeAll { $0.id == id }
            for shareIndex in config.shares.indices {
                config.shares[shareIndex].grants.removeAll { $0.principalID == id }
            }
        }
    }

    func groups(for userID: UUID) -> [LanShareGroup] {
        configuration.groups.filter { $0.userIDs.contains(userID) }
    }

    /// The adapter only understands accounts and the anonymous principal, so
    /// expand group grants into deduplicated per-account grants at launch.
    var runtimeConfiguration: LanSharingConfiguration {
        var runtime = configuration
        let enabledUsers = Set(configuration.users.filter(\.enabled).map(\.id))
        runtime.shares = configuration.shares.map { share in
            var item = share
            var merged: [UUID: LanShareGrant] = [:]
            for grant in share.grants {
                let principals: [UUID] = if grant.principalID == LanShareGrant.anonymousUserID {
                    [grant.principalID]
                } else {
                    configuration.groups.first { $0.id == grant.principalID }?.userIDs.filter(enabledUsers.contains) ?? []
                }
                for principal in principals {
                    var existing = merged[principal] ?? LanShareGrant(principalID: principal)
                    existing.read = existing.read || grant.read
                    existing.upload = existing.upload || grant.upload
                    existing.overwrite = existing.overwrite || grant.overwrite
                    existing.delete = existing.delete || grant.delete
                    merged[principal] = existing
                }
            }
            item.grants = merged.values
                .filter(\.read)
                .map { grant in
                    var grant = grant
                    if !grant.upload { grant.overwrite = false }
                    return grant
                }
                .sorted { $0.principalID.uuidString < $1.principalID.uuidString }
            return item
        }
        return runtime
    }

    func start() {
        guard !isStarting, !isRunning else { return }
        error = nil
        guard !AppGroup.isIsolated else { error = L10n.text("离屏测试不会开启共享。", "Offscreen tests do not start sharing."); return }
        guard !loadFailed else {
            error = L10n.text("共享配置无法读取。", "Sharing settings could not be read.")
            return
        }
        refreshAddresses()
        let ip = selectedIP
        guard !ip.isEmpty else {
            error = L10n.text("未找到局域网地址，请连接 Wi-Fi 或以太网。", "No LAN address found. Connect to Wi-Fi or Ethernet.")
            return
        }
        listeningIP = ip
        let previous = retired
        isStarting = true
        let token = UUID(); generation = token
        launchTask = Task { [weak self] in
            if let previous, previous.isRunning { await Task.detached { previous.waitUntilExit() }.value }
            guard !Task.isCancelled, let self, self.generation == token else { return }
            do { try self.launch(token: token, ip: ip) }
            catch { self.stop(); self.error = error.localizedDescription }
        }
    }

    private func startNetworkChecks() {
        networkCheckTask?.cancel()
        networkCheckTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self, self.isRunning else { return }
                self.networkChanged()
            }
        }
    }

    private func launch(token: UUID, ip: String) throws {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/miaoright-dufs")
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw LanSharingError.message(L10n.text("共享组件缺失，请重新安装妙右。", "The sharing component is missing. Reinstall MiaoRight.")) }
        let task = Process(), stdin = Pipe(), stdout = Pipe()
        task.executableURL = helper
        task.arguments = ["--miaoright"]
        task.standardInput = stdin; task.standardOutput = stdout
        task.standardError = FileHandle.nullDevice
        task.terminationHandler = { [weak self] process in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                self.stop()
                self.error = L10n.text("共享服务已停止。请检查端口是否被占用、文件访问及系统防火墙设置。", "Sharing stopped. Check for a port conflict, file permissions, or firewall restrictions.") + " (\(process.terminationStatus))"
            }
        }
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor in
                guard let self, self.generation == token, String(data: data, encoding: .utf8)?.contains("\"ready\"") == true else { return }
                self.isStarting = false; self.isRunning = true
                self.startNetworkChecks()
            }
        }
        process = task; input = stdin.fileHandleForWriting; output = stdout.fileHandleForReading
        try task.run()
        var runtime = runtimeConfiguration
        runtime.bindIP = ip
        runtime.shares = runtime.shares.filter { $0.enabled && $0.isAvailable }
        var data = try JSONEncoder().encode(runtime)
        data.append(0x0a)
        try stdin.fileHandleForWriting.write(contentsOf: data)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, self.generation == token, self.isStarting else { return }
            self.stop(); self.error = L10n.text("共享启动超时，请检查网络地址和端口。", "Sharing did not start in time. Check the network address and port.")
        }
    }

    func stop() {
        generation = UUID()
        networkCheckTask?.cancel(); networkCheckTask = nil
        listeningIP = nil
        launchTask?.cancel(); launchTask = nil
        output?.readabilityHandler = nil
        try? input?.close(); input = nil
        if let process { if process.isRunning { process.terminate() }; retired = process }
        process = nil; output = nil
        isRunning = false; isStarting = false
    }
}
