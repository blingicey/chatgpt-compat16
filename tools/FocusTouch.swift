// Compiled only into a standalone UI test runner on the simulator.
// Attach to the already running fixture. No activate, launch or typing.
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
import Foundation
import Darwin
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
        guard screen.contains(p) else { return XCTFail("CCTOUCH_target_offscreen") }
        let ready = DispatchSemaphore(value: 0)
        var token: Int32 = -1
        guard notify_register_dispatch("org.compat16.fixture.hittable", &token, .global(), { _ in
            ready.signal()
        }) == 0 else { return XCTFail("CCTOUCH_target_missing") }
        defer { notify_cancel(token) }
        let keyboard = app.keyboards.firstMatch
        for index in 0..<3 {
            let gate = app.descendants(matching: .any).matching(identifier: "cc_entry_\(index)").firstMatch
            guard gate.waitForExistence(timeout: 12), app.state == .runningForeground else {
                return XCTFail("CCTOUCH_target_missing_\(index)")
            }
            guard !keyboard.exists else { return XCTFail("CCTOUCH_keyboard_already_present") }
            // All AX queries are complete. A fresh screen is mounted now.
            // Wait only for the fixture's first successful hit test.
            notify_post("org.compat16.fixture.enter")
            guard ready.wait(timeout: .now() + 8) == .success else {
                return XCTFail("CCTOUCH_target_not_hittable_\(index)")
            }
            print("CCTOUCH_target_ready_\(index)")
            spot.tap()
            print("CCTOUCH_tap_returned_\(index)")
            guard keyboard.waitForExistence(timeout: 8),
                  !keyboard.frame.isEmpty, keyboard.frame.intersects(screen),
                  app.state == .runningForeground else {
                return XCTFail("CCTOUCH_keyboard_missing_\(index)")
            }
            print("CCTOUCH_keyboard_visible_\(index)")
            notify_post("org.compat16.fixture.leave")
        }
    }
}
