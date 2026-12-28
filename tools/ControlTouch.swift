// This runner attaches only to the synthetic compatibility fixture.
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
import Foundation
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
        // The fixture always runs on a portrait iPhone 14. Check its identity
        // and geometry together. SwiftUI may expose the same identifier on
        // both a wrapper and a child. They must identify the same tap point.
        let screen = app.frame
        guard abs(screen.width - 390) <= 1, abs(screen.height - 844) <= 1 else {
            return XCTFail("CCTOUCH_target_offscreen_size")
        }
        @MainActor func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x / screen.width, dy: y / screen.height))
        }
        @MainActor func target(_ name: String, _ label: String, _ point: XCUICoordinate) -> XCUIElement? {
            let query = app.descendants(matching: .any).matching(identifier: name)
            guard query.firstMatch.waitForExistence(timeout: 8) else {
                XCTFail("CCTOUCH_target_missing_\(name)")
                return nil
            }
            let p = point.screenPoint
            guard query.allElementsBoundByIndex.contains(where: {
                $0.identifier == name && $0.frame.contains(p)
            }) else {
                XCTFail("CCTOUCH_target_offscreen_\(name)")
                return nil
            }
            // The static label can belong to a nested accessibility element.
            // Never use a same-named control elsewhere on the screen.
            let named = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
            guard let item = named.allElementsBoundByIndex.first(where: {
                $0.frame.contains(p) && $0.frame.height <= 120 && $0.isHittable
            }), app.state == .runningForeground else {
                XCTFail("CCTOUCH_target_not_hittable_\(name)")
                return nil
            }
            return item
        }
        // 47 pt top inset, 64 pt pad, 12 pt spacing, 56 pt button,
        // 12 pt spacing, 64 pt first row. The button starts at x=18.
        let pad = at(195, 79), press = at(78, 151), outside = at(280, 151)
        guard target("cc_priority", "Priority", pad) != nil,
              let button = target("cc_action", "Action", press),
              let top = target("cc_scroll_start", "Start", at(195, 223)) else { return }
        let from = at(195, 660), to = at(195, 330)
        guard app.state == .runningForeground,
              [pad, press, outside, from, to].allSatisfy({ screen.contains($0.screenPoint) }),
              !button.frame.contains(outside.screenPoint),
              top.frame.maxY < to.screenPoint.y else { return XCTFail("CCTOUCH_target_offscreen") }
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
