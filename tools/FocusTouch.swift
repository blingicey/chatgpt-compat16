// Compiled only into a standalone UI test runner on the simulator.
// Attach to the already running fixture. No activate, launch or typing.
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
import Foundation
import CoreGraphics
import XCTest

final class FocusTouch: XCTestCase {
    @MainActor
    func testColdComposer() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "org.compat16.fixture")
        guard app.wait(for: .runningForeground, timeout: 10) else {
            return XCTFail("CCTOUCH_fixture_not_foreground")
        }
        print("CCTOUCH_foreground")
        // Portrait iPhone 14 fixture. The compact field is 44 pt high and
        // sits immediately above the 34 pt bottom safe area. The 10%
        // point lies inside both the SwiftUI text and the wide frame.
        let screen = app.frame
        guard abs(screen.width - 390) <= 1, abs(screen.height - 844) <= 1 else {
            return XCTFail("CCTOUCH_target_offscreen_size")
        }
        let spot = app.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 1 - 56 / screen.height))
        let p = spot.screenPoint
        let query = app.descendants(matching: .any).matching(identifier: "cc_compact")
        guard query.firstMatch.waitForExistence(timeout: 25) else {
            return XCTFail("CCTOUCH_target_missing")
        }
        // Ignore duplicate wrapper/child nodes at the same point. Check both
        // the fixture identifier and the fixed label at the touch location.
        guard screen.contains(p), query.allElementsBoundByIndex.contains(where: {
            $0.identifier == "cc_compact" && $0.frame.contains(p)
        }) else { return XCTFail("CCTOUCH_target_offscreen") }
        let named = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Ask Codex"))
        guard named.allElementsBoundByIndex.contains(where: {
            $0.frame.contains(p) && $0.frame.height <= 64 && $0.isHittable
        }) else { return XCTFail("CCTOUCH_target_not_hittable") }
        let keyboard = app.keyboards.firstMatch
        guard !keyboard.exists else { return XCTFail("CCTOUCH_keyboard_already_present") }
        guard app.state == .runningForeground else { return XCTFail("CCTOUCH_fixture_not_foreground") }
        print("CCTOUCH_target_ready")
        spot.tap()
        print("CCTOUCH_tap_returned")
        guard keyboard.waitForExistence(timeout: 8),
              !keyboard.frame.isEmpty, keyboard.frame.intersects(app.frame),
              app.state == .runningForeground else {
            return XCTFail("CCTOUCH_keyboard_missing")
        }
        print("CCTOUCH_keyboard_visible")
    }
}
