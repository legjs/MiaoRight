import Foundation
import MiaoRightShared
import Observation
import SwiftUI

@MainActor @Observable
final class FileTaskPresentation {
    static let shared = FileTaskPresentation()
    enum Kind: Sendable { case compress, rename }
    struct Request: Identifiable, Sendable {
        let id = UUID()
        let kind: Kind
        let urls: [URL]
        var encrypted = false
    }
    var request: Request?
    var isBusy = false
    var extractionProgress: Double?
    private var archiveWindow: NSWindow?
    private var previousFrontmost: NSRunningApplication?
    private var extractionWindow: NSWindow?

    func present(_ kind: Kind, urls: [URL], encrypted: Bool = false) {
        guard !isBusy else { return }
        let task = Request(kind: kind, urls: urls, encrypted: encrypted)
        if kind == .compress, !AppGroup.isIsolated {
            closeArchiveWindow()
            archiveWindow = showArchiveWindow(encrypted ? L10n.text("加密压缩", "Encrypt and Compress") : L10n.text("压缩文件", "Compress Files"), content: FileTaskView(request: task) {
                self.closeArchiveWindow()
            }.frame(width: 400).fixedSize(horizontal: false, vertical: true))
            return
        }
        request = task
        if !AppGroup.isIsolated { WindowActionStorage.shared.showMainWindow() }
    }

    func showExtractionProgress(moving: Bool = false) {
        let title = moving ? L10n.text("正在移动文件", "Moving Files") : L10n.text("正在解压", "Extracting")
        extractionWindow = showArchiveWindow(title, content: ExtractionProgressView(tasks: self, title: title), activate: !moving)
    }

    func closeExtractionProgress() {
        extractionWindow?.close()
        extractionWindow = nil
        restorePreviousFrontmost()
    }

    func closeArchiveWindow() {
        archiveWindow?.close()
        archiveWindow = nil
        restorePreviousFrontmost()
    }

    private func restorePreviousFrontmost() {
        defer { previousFrontmost = nil }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier,
              let previousFrontmost,
              previousFrontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !previousFrontmost.isTerminated else { return }
        _ = previousFrontmost.activate(options: [.activateAllWindows])
    }

    private func showArchiveWindow(_ title: String, content: some View, activate: Bool = true) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.styleMask = [.titled]
        window.isReleasedWhenClosed = false
        window.title = title
        window.center()
        if activate {
            previousFrontmost = NSWorkspace.shared.frontmostApplication
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
        return window
    }
}

private struct ExtractionProgressView: View {
    let tasks: FileTaskPresentation
    let title: String

    var body: some View {
        Group {
            if let progress = tasks.extractionProgress {
                ProgressView(value: progress) { Text(title) }
            } else {
                ProgressView { Text(title) }
                    .progressViewStyle(.linear)
            }
        }
        .frame(width: 300)
        .padding(24)
    }
}
