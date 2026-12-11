import AppKit
import Foundation
@testable import MiaoRightKit
import MiaoRightShared
import XCTest

final class CopyPathTests: XCTestCase {
    func testStockCopyPathRunsNatively() throws {
        let library = try XCTUnwrap(ScriptLibrary.libraryScript(named: "复制路径"))
        let script = Script(name: library.name, type: library.type, content: library.content)

        XCTAssertEqual(NativeAction(script: script), .copyPath)
        XCTAssertTrue(NativeAction.copyPath.requiresNativeRuntime)
    }

    @MainActor
    func testCopyPathWritesFullUnicodePath() throws {
        let path = "/tmp/妙右路径测试/服务中心工作内容梳理-刘涛-1203.docx"
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.miaoright.tests.copy-path.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }

        _ = try NativeActionExecutor.copyPath([URL(fileURLWithPath: path)], pasteboard: pasteboard)

        XCTAssertEqual(pasteboard.string(forType: .string), path)
    }
}
