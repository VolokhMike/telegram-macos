#if !canImport(AppKit)
import ColorPalette
import InputDataUI
import LoomCore
import LoomUI
import PlatformServices
import TelegramTheme
import ThemeSettings
import XCTest
@testable import ModelPreviewUI

final class ModelPreviewBubbleTests: XCTestCase {
    override class func setUp() {
        let pixel = LoomImage(LoomPixelImage(width: 1, height: 1, bytesPerRow: 4, pixels: [0, 0, 0, 255])!, size: CGSize(width: 1, height: 1))
        TelegramThemeHooks.install(TelegramThemeHooks(image: { _ in pixel }, icons: { generateIcons(from: $0, bubbled: $1) }, setDefaultTheme: { _ in },
                                                      liteMode: { .standart }, darkAppearance: { theme }))
        telegramUpdateTheme(generateTheme(palette: dayClassicPalette, cloudTheme: nil, bubbled: false, fontSize: 13, wallpaper: ThemeWallpaper(), liquidGlass: false),
                            window: nil, animated: false)
    }

    private func click(_ window: PortableWindow, control: Bool = false) {
        for kind in [PlatformEventKind.mouseDown, .mouseUp] {
            window.sendEvent(DesktopInputEvent(typeMask: kind.mask, kind: kind, hostWindow: window, clickCount: 1, modifiers: control ? .control : [], location: CGPoint(x: 100, y: 60)))
        }
    }

    func testClicksReachTheHandlerThatFitsTheState() {
        let bubble = ModelPreviewBubbleView(), window = PortableWindow(size: CGSize(width: 200, height: 120))
        bubble.view.frame = window.root.bounds
        window.root.addSubview(bubble.view)
        var handlers: [String] = []
        bubble.fetchHandler = { handlers.append("fetch") }
        bubble.fallbackHandler = { handlers.append("fallback") }
        click(window, control: true)
        XCTAssertEqual(handlers, [])
        click(window)
        XCTAssertEqual(handlers, ["fetch"])

        bubble.update(path: "/cube.obj", fileName: "cube.obj", mimeType: nil, backgroundColor: .white, foregroundColor: .black, isDark: false)
        click(window)
        XCTAssertEqual(handlers, ["fetch"])
        let end = Date().addingTimeInterval(5)
        while bubble.view.runtime.value(of: "failed") != .bool(true), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        click(window)
        XCTAssertEqual(handlers, ["fetch", "fallback"])
    }
}
#endif
