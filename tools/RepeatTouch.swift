// This runner attaches only to the synthetic page of ccSelftestTapRepeat16 in shim/T_Taps16.swift.
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
import Foundation
import CoreGraphics
import XCTest

final class RepeatTouch: XCTestCase {
    @MainActor
    func testRepeat() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "org.compat16.fixture")
        guard app.wait(for: .runningForeground, timeout: 10) else { return XCTFail("CCTOUCH_fixture_not_foreground") }
        print("CCTOUCH_foreground")
        let screen = app.frame
        guard abs(screen.width - 390) <= 1, abs(screen.height - 844) <= 1 else { return XCTFail("CCTOUCH_target_offscreen_size") }
        // 47 pt top inset, then pads of 50 pt with 10 pt between them.
        @MainActor func row(_ index: Int) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (72 + 60 * CGFloat(index)) / screen.height))
        }
        print("CCTOUCH_target_ready")
        for _ in 0..<12 {
            for index in 0..<4 { row(index).tap(); Thread.sleep(forTimeInterval: 0.3) }
        }
        print("CCTOUCH_hold_returned")
        // The first tap after a scroll, while the list may still be moving.
        @MainActor func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x / screen.width, dy: y / screen.height))
        }
        for index in 0..<20 {
            at(195, 520).press(forDuration: 0.05, thenDragTo: at(195, 380))
            row(index % 4).tap()
        }
        print("CCTOUCH_scroll_returned")
        row(4).tap()
        print("CCTOUCH_tap_returned")
        guard app.state == .runningForeground else { return XCTFail("CCTOUCH_fixture_not_foreground") }
    }
}
