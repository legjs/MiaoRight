import AppKit
@testable import MiaoRightKit
import XCTest

@MainActor
final class PromptAlertTests: XCTestCase {
    /// XCTest 的内存检查器会在用例结束时检查对象释放,
    /// AppKit 的窗口与字段编辑器在这里被释放会触发崩溃。
    /// 因此把窗口保留到进程结束,避免检查器介入。
    private static var retainedWindows: [NSWindow] = []

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 60),
                              styleMask: [.titled], backing: .buffered, defer: false)
        Self.retainedWindows.append(window)
        return window
    }

    func testPromptAlertFocusesAndSelectsInputText() throws {
        let alert = PromptAlert()
        let field = PromptTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = "未命名.docx"
        alert.focusedView = field
        alert.accessoryView = field
        alert.addButton(withTitle: "创建")
        alert.addButton(withTitle: "取消")

        alert.prepareInputFocus()

        let editor = try XCTUnwrap(field.currentEditor())
        XCTAssertEqual(editor.selectedRange.length, ("未命名.docx" as NSString).length)
    }

    func testPromptTextFieldSelectsEverythingWhenFocused() throws {
        let window = makeWindow()
        let field = PromptTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = "未命名"
        window.contentView?.addSubview(field)

        XCTAssertTrue(window.makeFirstResponder(field))

        let editor = try XCTUnwrap(field.currentEditor())
        XCTAssertEqual(editor.selectedRange.length, ("未命名" as NSString).length)
    }

    func testBaseNameOnlySelectionKeepsExtension() throws {
        let window = makeWindow()
        let field = PromptTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = "未命名.xlsx"
        field.selectsBaseNameOnly = true
        window.contentView?.addSubview(field)

        XCTAssertTrue(window.makeFirstResponder(field))

        let editor = try XCTUnwrap(field.currentEditor())
        XCTAssertEqual(editor.selectedRange.length, ("未命名" as NSString).length)
        XCTAssertEqual(editor.selectedRange.location, 0)
        XCTAssertEqual(field.stringValue, "未命名.xlsx")
    }

    func testBaseNameOnlySelectionWithoutExtensionSelectsEverything() throws {
        let window = makeWindow()
        let field = PromptTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = "未命名文件夹"
        field.selectsBaseNameOnly = true
        window.contentView?.addSubview(field)

        XCTAssertTrue(window.makeFirstResponder(field))

        let editor = try XCTUnwrap(field.currentEditor())
        XCTAssertEqual(editor.selectedRange.length, ("未命名文件夹" as NSString).length)
    }
}
