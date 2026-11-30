import Foundation

/// Finder reads only shared paths, without loading account settings.
public enum LanSharingIndex {
    public static let actionName = "加入局域网共享…"
    private static let key = "lanSharing.sharedPaths"

    public static func path(for url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL.path
    }

    public static func load() -> Set<String> {
        Set(AppGroup.userDefaults?.stringArray(forKey: key) ?? [])
    }

    public static func publish(_ paths: [String]) {
        AppGroup.userDefaults?.set(paths, forKey: key)
    }
}
