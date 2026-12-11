@testable import MiaoRightKit
import XCTest

@MainActor
final class ForegroundPromptTests: XCTestCase {
    func testFocusReturnsToPreviousAppOnlyWhileMiaoRightIsFrontmost() {
        let selfPID: pid_t = 100

        XCTAssertTrue(ForegroundPrompt.shouldRestoreFocus(currentPID: selfPID, previousPID: 200, selfPID: selfPID))
        XCTAssertFalse(ForegroundPrompt.shouldRestoreFocus(currentPID: 300, previousPID: 200, selfPID: selfPID))
    }

    func testFocusIsNotRestoredToMiaoRightItselfOrWithoutPreviousApp() {
        let selfPID: pid_t = 100

        XCTAssertFalse(ForegroundPrompt.shouldRestoreFocus(currentPID: selfPID, previousPID: selfPID, selfPID: selfPID))
        XCTAssertFalse(ForegroundPrompt.shouldRestoreFocus(currentPID: selfPID, previousPID: nil, selfPID: selfPID))
    }
}
