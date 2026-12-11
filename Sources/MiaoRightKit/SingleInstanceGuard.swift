import AppKit
import Foundation
import MiaoRightShared

/// 单实例守卫:同一个应用只允许一个主进程运行。
/// 用 flock 锁住本地锁文件,进程退出(含被强杀)时锁由系统自动释放,不会留下死锁状态。
@MainActor
public final class SingleInstanceGuard {
    public enum Outcome: Equatable {
        /// 取得锁,当前进程是唯一实例。
        case acquired
        /// 锁已被其他实例持有,当前进程应退出。
        case duplicate
    }

    public static let shared = SingleInstanceGuard(enabled: !AppGroup.isIsolated)

    private let lockURL: URL
    private let enabled: Bool
    private var descriptor: Int32 = -1

    public init(lockURL: URL = SingleInstanceGuard.defaultLockURL(), enabled: Bool = true) {
        self.lockURL = lockURL
        self.enabled = enabled
    }

    deinit {
        // 关闭描述符即释放 flock,锁不会因为对象销毁而残留。
        if descriptor >= 0 { close(descriptor) }
    }

    /// 尝试成为唯一实例。已持有锁时重复调用仍返回 acquired。
    public func acquire() -> Outcome {
        guard descriptor < 0 else { return .acquired }
        guard enabled else { return .acquired }
        try? FileManager.default.createDirectory(at: lockURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(lockURL.path, O_RDWR | O_CREAT, 0o644)
        guard descriptor >= 0 else {
            // 拿不到锁文件时宁可放行,也不阻止用户启动应用。
            return .acquired
        }
        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            self.descriptor = descriptor
            return .acquired
        }
        close(descriptor)
        return .duplicate
    }

    /// 把请求交给已运行的实例,然后当前进程可以退出。
    public static func handOffToRunningInstance() {
        let center = DistributedNotificationCenter.default()
        if ProcessInfo.processInfo.arguments.contains("--miaoright-execution-requested") {
            // 由访达动作触发的启动:只需让已在运行的实例执行请求,不要弹设置窗口。
            center.postNotificationName(CrossProcessNotifications.executeScript, object: nil, userInfo: nil, deliverImmediately: true)
        } else {
            center.postNotificationName(CrossProcessNotifications.openMainWindow, object: nil, userInfo: nil, deliverImmediately: true)
        }
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let candidates = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }
        // 开发版与正式版共用 Bundle ID,优先唤醒同一个应用路径的实例。
        let ownPath = Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        let target = candidates.first {
            $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path == ownPath
        } ?? candidates.first
        target?.activate(options: [.activateAllWindows])
    }

    /// 锁文件按 Bundle ID 划定:开发版与正式版共用同一个 App Group 与菜单栏位置,
    /// 同时运行会出现两个菜单栏图标并互相覆盖剪贴板库,因此只允许一个实例。
    public static func defaultLockURL() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let identity = Bundle.main.bundleIdentifier ?? Bundle.main.bundleURL.lastPathComponent
        var hash: UInt64 = 1469598103331612463
        for byte in identity.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1099511628211
        }
        return support.appendingPathComponent("MiaoRight", isDirectory: true)
            .appendingPathComponent("instance-\(String(hash, radix: 16)).lock")
    }
}
