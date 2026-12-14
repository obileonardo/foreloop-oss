import ForeloopCore
import Foundation
import Testing

/// The lights take macOS's own place in a window with a toolbar (measured on macOS 27.2), and a title bar built on them
/// leaves as much room below them as above.
@Test func trafficLightsTakeTheToolbarPlace() {
    #expect(WindowLights.inset(compact: false) == (19, 19))
    #expect(WindowLights.inset(compact: true) == (12, 13))
    #expect(WindowLights.centre(compact: false) == 26)
    #expect(WindowLights.centre(compact: true) == 20)
    for compact in [false, true] {
        let top = WindowLights.inset(compact: compact).top
        let band = WindowLights.bandHeight(compact: compact)
        #expect(band - top - WindowLights.buttonSize == top, "as much room below the lights as above")
        #expect(band == 2 * WindowLights.centre(compact: compact))
    }
}

@Test func fullScreenClearsOnlyTheOverlappingPartOfTheCameraHousing() {
    #expect(WindowLights.fullScreenInset(windowTop: 982, screenTop: 982, safeTop: 32) == 32)
    #expect(WindowLights.fullScreenInset(windowTop: 950, screenTop: 982, safeTop: 32) == 0)
    #expect(WindowLights.fullScreenInset(windowTop: -16, screenTop: 0, safeTop: 32) == 16)
    #expect(WindowLights.fullScreenInset(windowTop: 1080, screenTop: 1080, safeTop: 0) == 0)
}

@Test func trafficLightsRetainNativeSpacingDuringPartialResets() {
    func light(at x: CGFloat) -> CGRect { CGRect(x: x, y: 9, width: 14, height: 14) }
    var spacing = WindowLights.Spacing()
    spacing.measure(close: light(at: 19), minimize: light(at: 29), zoom: light(at: 49))
    #expect(spacing.gap == nil)
    spacing.measure(close: light(at: 9), minimize: light(at: 29), zoom: light(at: 49))
    #expect(spacing.gap == 6)
    spacing.measure(close: light(at: 19), minimize: light(at: 29), zoom: light(at: 49))
    spacing.measure(close: light(at: 12), minimize: light(at: 43), zoom: light(at: 74))
    #expect(spacing.gap == 6)
}
