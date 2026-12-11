import Foundation
@testable import MiaoRightKit
import MiaoRightShared
import XCTest

final class ContextMenuNewActionsTests: XCTestCase {
    func testNewActionsGroupBeforeMoreActions() {
        let names = ["解压到当前文件夹", "新建 TXT 文档", "新建文件夹", "彻底删除"]
        let actions = names.map { QuickMenuAction(id: UUID(), name: $0, icon: "doc") }

        let sections = QuickMenuPlan.sections(for: actions)

        let newSection = try? XCTUnwrap(sections.first { $0.title == L10n.text("新建", "New") })
        XCTAssertEqual(newSection?.actions.map(\.name), ["新建 TXT 文档", "新建文件夹"])
        let more = try? XCTUnwrap(sections.first { $0.title == L10n.text("更多操作", "More Actions") })
        XCTAssertEqual(more?.actions.map(\.name), ["彻底删除"])
        XCTAssertFalse(sections.contains { $0.actions.contains { $0.name == "新建文件夹" } && $0.title == L10n.text("更多操作", "More Actions") })
    }

    func testExtractInputTreatsRarAsArchive() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let archive = root.appendingPathComponent("sample.rar")
        try Data("Rar!".utf8).write(to: archive)

        let input = try ArchiveInput(archive)

        XCTAssertEqual(input.type, "rar")
    }
}
