import XCTest

extension XCTestCase {
    /// Scrolls Home until the card is fully visible above the mini-player, then taps it.
    @MainActor func tapHomeCard(_ identifier: String, in app: XCUIApplication) {
        let card = app.buttons[identifier]
        var visible = false
        for _ in 0..<8 {
            let top = app.navigationBars.firstMatch.frame.maxY + 4
            let mini = app.otherElements["miniPlayer"]
            let bottom = mini.exists ? mini.frame.minY : app.frame.maxY - 100
            // XCUI reports a partly clipped card as hittable, but taps its center behind the mini-player.
            if card.exists && card.isHittable && card.frame.minY >= top && card.frame.maxY <= bottom {
                visible = true
                break
            }
            let center = (top + bottom) / 2
            let distance = card.exists ? min(max(card.frame.midY - center, -250), 250) : 250
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.frame.midX, dy: center))
            start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -distance)),
                        withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(visible, "Home card \(identifier) must be fully visible above the mini-player")
        XCTAssertTrue(card.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        card.tap()
    }
}
