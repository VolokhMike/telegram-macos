import Foundation
import LoomCore
import LoomSignalBridge
import LoomUI
import PlatformServices
import Postbox
import Strings
import TelegramCore
import XCTest
@testable import AppWiring

private final class Key: LoomInputEvent {
    let eventKind = LoomEventKind.keyDown, keyCode: UInt16, eventModifiers: LoomModifierFlags, eventPhase: LoomEventPhase = [], eventWindow: LoomHostWindow? = nil, eventMomentum: LoomEventPhase = [], rawScrollDelta = (x: 0.0, y: 0.0, count: 0)
    let timestamp = 0.0, locationInWindow = CGPoint.zero, eventNumber = 0, clickCount = 0, deltaX: CGFloat = 0, deltaY: CGFloat = 0, scrollingDeltaX: CGFloat = 0, scrollingDeltaY: CGFloat = 0, hasPreciseScrollingDeltas = true
    let isDirectionInvertedFromDevice = true, magnification: CGFloat = 0, rotation: Float = 0, isARepeat = false, characters: String? = nil, charactersIgnoringModifiers: String? = nil

    init(_ key: KeyboardKey, _ modifiers: LoomModifierFlags = []) { (keyCode, eventModifiers) = (key.rawValue, modifiers) }
}

final class AppLockTests: WiringTestCase {
    func testNothingIsChangedBeforeTheLockIsKnownAndWhileItIsClosed() throws {
        let context = try account(), lock = context.sharedContext.lock, requests = SpotlightRequests { context }
        let found = SpotlightIdentifier(recordId: AccountRecordId(rawValue: 77), peerId: context.peerId)
        XCTAssertTrue(lock.refusesChanges)
        lock.start(AppLock.Host(windows: { [] }, hideContent: { _ in }, erase: { false }))
        waitUntil("Without a passcode the app is open") { !lock.refusesChanges }
        lock.update { $0.isScreenLocked = true }
        XCTAssertTrue(lock.refusesChanges)
        lock.update { $0.isScreenLocked = false; $0.isPasscodeLocked = true }
        XCTAssertTrue(lock.refusesChanges)
        requests.open(.open(id: found.stringValue, terms: []))
        XCTAssertEqual(context.sharedContext.switched, [])
        lock.update { $0.isPasscodeLocked = false }
        XCTAssertFalse(lock.refusesChanges)
        XCTAssertEqual(context.sharedContext.switched, [found.recordId])
    }

    func testTheLockScreenTakesTheShortcutsOfTheWindowAndLeavesItsOwnKeys() {
        let page = NSObject(), lock = NSObject()
        var pressed: [String] = []
        func press(_ key: KeyboardKey, _ modifiers: LoomModifierFlags = []) { _ = window.router.key(Key(key, modifiers), isKeyWindow: { true }) }
        window.makeKeyAndOrderFront(nil)
        window.set(.Tab, .control, with: page, priority: .supreme) { _ in pressed.append("chats"); return .invoked }
        window.set(.Return, nil, with: page, priority: .modal) { _ in pressed.append("return"); return .invoked }
        AppLock.blockShortcuts(in: window, for: lock)
        press(.Tab, .control)
        press(.Return)
        XCTAssertEqual(pressed, ["return"])
        window.removeAllHandlers(for: lock)
        press(.Tab, .control)
        XCTAssertEqual(pressed, ["return", "chats"])
    }
}
