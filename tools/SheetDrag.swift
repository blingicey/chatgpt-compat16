// Only the public synthetic host is eligible for this coordinate drag.
#if !targetEnvironment(simulator)
#error("This UI test requires an iOS simulator.")
#endif
import CoreGraphics
import XCTest

final class SheetDrag: XCTestCase {
    @MainActor
    func testLibraryDismiss() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "org.compat16.fixture")
        guard app.wait(for: .runningForeground, timeout: 10) else {
            return XCTFail("CCTOUCH_fixture_not_foreground")
        }
        print("CCTOUCH_foreground")
        let query = app.descendants(matching: .any).matching(identifier: "cc_library_drag")
        let item = query.firstMatch
        guard item.waitForExistence(timeout: 25) else { return XCTFail("CCTOUCH_target_missing") }
        guard query.count == 1, item.identifier == "cc_library_drag" else {
            return XCTFail("CCTOUCH_target_ambiguous")
        }
        guard item.isHittable else { return XCTFail("CCTOUCH_target_not_hittable") }
        let from = item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93))
        guard app.state == .runningForeground, item.frame.contains(from.screenPoint),
              app.frame.contains(from.screenPoint), app.frame.contains(to.screenPoint),
              to.screenPoint.y - from.screenPoint.y > app.frame.height * 0.28 else {
            return XCTFail("CCTOUCH_target_offscreen")
        }
        print("CCTOUCH_target_ready")
        from.press(forDuration: 0.1, thenDragTo: to)
        print("CCTOUCH_drag_returned")
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: item)
        guard XCTWaiter.wait(for: [gone], timeout: 10) == .completed, app.state == .runningForeground else {
            return XCTFail("CCTOUCH_dismiss_missing")
        }
        print("CCTOUCH_sheet_gone")
    }
}
