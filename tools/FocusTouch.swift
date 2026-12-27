// Compiled only into a standalone UI test runner on the simulator.
// Attach to the already running fixture. No activate, launch or typing.
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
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
        let query = app.descendants(matching: .any).matching(identifier: "cc_compact")
        let item = query.firstMatch
        guard item.waitForExistence(timeout: 35) else {
            return XCTFail("CCTOUCH_target_missing")
        }
        guard query.count == 1, item.identifier == "cc_compact" else {
            return XCTFail("CCTOUCH_target_ambiguous")
        }
        guard item.isHittable else { return XCTFail("CCTOUCH_target_not_hittable") }
        let keyboard = app.keyboards.firstMatch
        guard !keyboard.exists else { return XCTFail("CCTOUCH_keyboard_already_present") }
        let spot = item.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.50))
        guard app.state == .runningForeground,
              app.frame.contains(spot.screenPoint), item.frame.contains(spot.screenPoint) else {
            return XCTFail("CCTOUCH_target_offscreen")
        }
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
