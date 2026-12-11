import Foundation

/// 主程序与 Finder 扩展之间的跨进程通知名。
/// 放在共享层,保证两侧使用同一份字符串。
public enum CrossProcessNotifications {
    /// 让已运行的主程序显示设置窗口。
    public static let openMainWindow = Notification.Name("com.miaoright.openMainWindow")
    /// 通知已运行的主程序认领待执行的请求。
    public static let executeScript = Notification.Name("com.miaoright.executeScript")
}
