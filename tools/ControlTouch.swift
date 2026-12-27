// This runner attaches only to the synthetic compatibility fixture.
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
import CoreGraphics
import XCTest

final class ControlTouch: XCTestCase {
    @MainActor
    func testPriorityAndControls() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "org.compat16.fixture")
        guard app.wait(for: .runningForeground, timeout: 10) else {
            return XCTFail("CCTOUCH_fixture_not_foreground")
        }
        print("CCTOUCH_foreground")
        @MainActor func target(_ name: String) -> XCUIElement? {
            let query = app.descendants(matching: .any).matching(identifier: name)
            let item = query.firstMatch
            guard item.waitForExistence(timeout: 8) else {
                XCTFail("CCTOUCH_target_missing")
                return nil
            }
            guard query.count == 1, item.identifier == name else {
                XCTFail("CCTOUCH_target_ambiguous")
                return nil
            }
            guard item.isHittable, app.state == .runningForeground else {
                XCTFail("CCTOUCH_target_not_hittable")
                return nil
            }
            return item
        }
        guard let priority = target("cc_priority"), let button = target("cc_action"),
              let top = target("cc_scroll_start") else { return }
        let list = app.scrollViews.firstMatch
        guard app.scrollViews.count == 1, list.exists else { return XCTFail("CCTOUCH_target_missing") }
        let center = CGVector(dx: 0.5, dy: 0.5)
        let pad = priority.coordinate(withNormalizedOffset: center)
        let press = button.coordinate(withNormalizedOffset: center)
        let outside = press.withOffset(CGVector(dx: button.frame.width * 1.6, dy: 0))
        let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74))
        let to = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        guard app.state == .runningForeground,
              [pad, press, outside, from, to].allSatisfy({ app.frame.contains($0.screenPoint) }),
              !button.frame.contains(outside.screenPoint) else { return XCTFail("CCTOUCH_target_offscreen") }
        print("CCTOUCH_target_ready")
        pad.tap()
        print("CCTOUCH_tap_returned")
        guard app.state == .runningForeground else { return XCTFail("CCTOUCH_fixture_not_foreground") }
        pad.press(forDuration: 1.1)
        print("CCTOUCH_hold_returned")
        guard app.state == .runningForeground else { return XCTFail("CCTOUCH_fixture_not_foreground") }
        press.tap()
        print("CCTOUCH_button_returned")
        guard app.state == .runningForeground else { return XCTFail("CCTOUCH_fixture_not_foreground") }
        press.press(forDuration: 0.12, thenDragTo: outside)
        print("CCTOUCH_cancel_returned")
        guard app.state == .runningForeground, top.isHittable else { return XCTFail("CCTOUCH_target_not_hittable") }
        let initialY = top.frame.minY
        from.press(forDuration: 0.12, thenDragTo: to)
        print("CCTOUCH_scroll_returned")
        guard app.state == .runningForeground,
              !top.exists || !top.isHittable || initialY - top.frame.minY > 60 else {
            return XCTFail("CCTOUCH_scroll_missing")
        }
    }
}
