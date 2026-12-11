import Foundation
@testable import MiaoRightKit
import MiaoRightShared
import XCTest

final class CutPasteRecoveryTests: XCTestCase {
    func testCancellingCutPreventsPasteAndPreservesOriginal() throws {
        try XCTSkipUnless(AppGroup.isIsolated)
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let destination = root.appendingPathComponent("destination", isDirectory: true)
        try manager.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root); CutClipboard.clear() }
        let source = root.appendingPathComponent("example.txt")
        let contents = Data("example".utf8)
        try contents.write(to: source)
        _ = try NativeActionExecutor.cutItems([source])
        XCTAssertEqual(CutClipboard.load()?.paths, [source.path])

        NativeActionExecutor.cancelCut()

        XCTAssertNil(CutClipboard.load())
        XCTAssertThrowsError(try NativeActionExecutor.pasteItems([destination]))
        XCTAssertEqual(try Data(contentsOf: source), contents)
        XCTAssertTrue(try manager.contentsOfDirectory(atPath: destination.path).isEmpty)
    }

    func testPasteIgnoresLegacyConfirmationAndSuccessNotifications() throws {
        let library = try XCTUnwrap(ScriptLibrary.libraryScript(named: ActionID.paste))
        let paste = Script(name: library.name, type: library.type, content: library.content, confirmBeforeRun: true)
        XCTAssertFalse(ScriptExecutor.shouldConfirm(paste))
        let result = ScriptExecutionResult.success(scriptName: ActionID.paste, output: "Moved")
        XCTAssertEqual(ScriptExecutor.outputSink(for: paste, result: result), .none)
    }

    @MainActor
    func testExecutorMovesCutFileAndKeepsUndoReceipt() async throws {
        try XCTSkipUnless(AppGroup.isIsolated)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let destination = root.appendingPathComponent("destination", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root); CutClipboard.clear() }
        let source = root.appendingPathComponent("example.txt")
        let output = destination.appendingPathComponent(source.lastPathComponent)
        try Data("example".utf8).write(to: source)
        try CutClipboard.save(paths: [source.path])
        let library = try XCTUnwrap(ScriptLibrary.libraryScript(named: ActionID.paste))
        let paste = Script(name: library.name, type: library.type, content: library.content)

        await ScriptExecutor.shared.execute(script: paste, withPaths: [destination.path])

        let result = try XCTUnwrap(ScriptExecutor.lastResult)
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.outputPaths, [output.path])
        let undoID = try XCTUnwrap(result.undoID)
        XCTAssertNil(CutClipboard.load())
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        _ = try FileOperationJournal.shared.undo(undoID)
        XCTAssertEqual(try Data(contentsOf: source), Data("example".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testFailedPasteKeepsUnfinishedFilesAndAvoidsOverwriting() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let source = root.appendingPathComponent("source", isDirectory: true)
        let target = root.appendingPathComponent("target", isDirectory: true)
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root); CutClipboard.clear() }
        let file = source.appendingPathComponent("example.txt")
        let missing = source.appendingPathComponent("missing.txt")
        try Data("new".utf8).write(to: file)
        let existing = target.appendingPathComponent("example.txt")
        try Data("existing".utf8).write(to: existing)
        try CutClipboard.save(paths: [file.path, missing.path])
        do { _ = try NativeActionExecutor.pasteItems([target]); XCTFail("Missing file must report a failure") }
        catch { }
        XCTAssertEqual(CutClipboard.load()?.paths, [missing.path])
        XCTAssertFalse(fm.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: existing), Data("existing".utf8))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: target.path).count, 2)
    }

    func testPastingIntoSameFolderDoesNotRenameOriginal() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder); CutClipboard.clear() }
        let file = folder.appendingPathComponent("original.txt")
        try Data("sample".utf8).write(to: file)
        try CutClipboard.save(paths: [file.path])
        _ = try NativeActionExecutor.pasteItems([folder])
        XCTAssertTrue(fm.fileExists(atPath: file.path))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path), ["original.txt"])
        XCTAssertEqual(CutClipboard.load()?.paths, [file.path])
    }
}
    @MainActor
    func testCutItemsRecordsHistoryAndSkipsSystemPasteboardWhenIsolated() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root); CutClipboard.clear() }
        let file = root.appendingPathComponent("example.txt")
        try Data("sample".utf8).write(to: file)

        let output = try NativeActionExecutor.cutItems([file])

        XCTAssertEqual(CutClipboard.load()?.paths, [file.path])
        XCTAssertTrue(output.contains("已剪切"), output)
    }

    @MainActor
    func testRecordFilesMarksCutHistoryEntry() throws {
        let service = ClipboardHistoryService.shared
        let path = "/tmp/example-cut.txt"
        XCTAssertTrue(service.recordFiles([path], isCut: true))
        XCTAssertEqual(service.items.first?.isCut, true)
        XCTAssertEqual(service.items.first?.kind, .files)
        service.remove(service.items.first!)
        XCTAssertFalse(service.recordFiles([], isCut: true))
    }
