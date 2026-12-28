// This runner attaches only to the synthetic compatibility fixture (shim/T_Taps16.swift).
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
import Foundation
import CoreGraphics
import XCTest

final class TapsTouch: XCTestCase {
    @MainActor
    func testTaps() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "org.compat16.fixture")
        guard app.wait(for: .runningForeground, timeout: 10) else { return XCTFail("CCTOUCH_fixture_not_foreground") }
        print("CCTOUCH_foreground")
        let screen = app.frame
        guard abs(screen.width - 390) <= 1, abs(screen.height - 844) <= 1 else { return XCTFail("CCTOUCH_target_offscreen_size") }
        @MainActor func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x / screen.width, dy: y / screen.height))
        }
        // 47 pt top inset, then pads of 50 pt with 10 pt between them; the scroll view is 200 pt high.
        let mode = at(195, 72), send = at(195, 132), code = at(105, 192), beside = at(280, 192), scrolled = at(105, 252)
        let plus = at(195, 462), native = at(195, 522), end = at(195, 582)
        print("CCTOUCH_target_ready")
        func pause() { Thread.sleep(forTimeInterval: 0.5) }
        for point in [send, code, scrolled, mode, send, code, beside, scrolled] {
            point.tap(); pause()
            guard app.state == .runningForeground else { return XCTFail("CCTOUCH_fixture_not_foreground") }
        }
        print("CCTOUCH_tap_returned")
        // From the button, which must not act. On a slow machine the button already has the touch and the page stays where it
        // is, as UIKit has it. Then from beside it, where the page must follow.
        scrolled.press(forDuration: 0.1, thenDragTo: at(105, 120)); pause()
        at(280, 372).press(forDuration: 0.1, thenDragTo: at(280, 240)); pause()
        print("CCTOUCH_scroll_returned")
        for point in [plus, native] { point.tap(); pause(); point.press(forDuration: 1.2); pause() }
        print("CCTOUCH_hold_returned")
        end.tap()
        guard app.state == .runningForeground else { return XCTFail("CCTOUCH_fixture_not_foreground") }
        print("CCTOUCH_button_returned")
    }
}
