import Foundation
@testable import MiaoRightKit
import MiaoRightShared
import XCTest

@MainActor
final class SingleInstanceGuardTests: XCTestCase {
    private func lockURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("MiaoRight-SingleInstance-\(UUID().uuidString).lock")
    }

    func testSecondGuardOnSameLockFileIsRejected() {
        let url = lockURL()
        let first = SingleInstanceGuard(lockURL: url)
        let second = SingleInstanceGuard(lockURL: url)

        XCTAssertEqual(first.acquire(), .acquired)
        XCTAssertEqual(second.acquire(), .duplicate)
    }

    func testGuardReleasesLockWhenItGoesAway() {
        let url = lockURL()
        var first: SingleInstanceGuard? = SingleInstanceGuard(lockURL: url)
        XCTAssertEqual(first?.acquire(), .acquired)
        var second: SingleInstanceGuard? = SingleInstanceGuard(lockURL: url)
        XCTAssertEqual(second?.acquire(), .duplicate)

        first = nil
        second = nil
        let third = SingleInstanceGuard(lockURL: url)
        XCTAssertEqual(third.acquire(), .acquired)
    }

    func testLockFileIsScopedToApplicationSupport() throws {
        let url = SingleInstanceGuard.defaultLockURL()
        let support = try XCTUnwrap(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
        XCTAssertTrue(url.path.hasPrefix(support.path))
        XCTAssertTrue(url.lastPathComponent.hasPrefix("instance-"))
    }

    func testDisabledGuardNeverBlocksSecondInstance() {
        let url = lockURL()
        let first = SingleInstanceGuard(lockURL: url, enabled: false)
        let second = SingleInstanceGuard(lockURL: url, enabled: false)

        XCTAssertEqual(first.acquire(), .acquired)
        XCTAssertEqual(second.acquire(), .acquired)
    }
}
