// Compiled only into a standalone UI test runner on the simulator.
// Attach to the already running fixture. No activate, launch or typing.
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
import Foundation
import CoreFoundation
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
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        func signal(_ event: String) {
            CFNotificationCenterPostNotification(center, CFNotificationName(rawValue: event as CFString), nil, nil, true)
        }
        let keyboard = app.keyboards.firstMatch
        for index in 0..<3 {
            let gate = app.descendants(matching: .any).matching(identifier: "cc_entry_\(index)").firstMatch
            guard gate.waitForExistence(timeout: 12), app.state == .runningForeground else {
                return XCTFail("CCTOUCH_target_missing_\(index)")
            }
            guard !keyboard.exists else { return XCTFail("CCTOUCH_keyboard_already_present") }
            // All AX queries are complete. A fresh screen is mounted now.
            // Wait only for the fixture's first successful hit test.
            let ready = XCTestExpectation(description: "hittable")
            let observer = Unmanaged.passUnretained(ready).toOpaque()
            CFNotificationCenterAddObserver(center, observer, { _, ref, _, _, _ in
                if let ref { Unmanaged<XCTestExpectation>.fromOpaque(ref).takeUnretainedValue().fulfill() }
            }, "org.compat16.fixture.hittable" as CFString, nil, .deliverImmediately)
            signal("org.compat16.fixture.enter")
            let status = XCTWaiter.wait(for: [ready], timeout: 8)
            CFNotificationCenterRemoveEveryObserver(center, observer)
            guard status == .completed else {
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
            signal("org.compat16.fixture.leave")
        }
    }
}
