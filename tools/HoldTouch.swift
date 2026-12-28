// This runner attaches only to the synthetic page of shim/T_HoldTap16.swift.
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
import Foundation
import CoreGraphics
import XCTest

final class HoldTouch: XCTestCase {
    @MainActor
    func testHolds() {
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
        func pause() { Thread.sleep(forTimeInterval: 0.6) }
        for index in 0..<6 {
            row(index).tap(); pause()
            for time in [0.7, 1.1, 1.6] { row(index).press(forDuration: time); pause() }
        }
        print("CCTOUCH_hold_returned")
        for index in [6, 7, 8] { row(index).tap(); pause() }
        row(9).tap(); pause()
        row(8).press(forDuration: 1.2); pause(); pause()
        print("CCTOUCH_tap_returned")
        guard app.state == .runningForeground else { return XCTFail("CCTOUCH_fixture_not_foreground") }
    }
}
