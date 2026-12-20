//
//  LauncherWidgetTests.swift
//  AppTests
//

import XCTest
import PockKit
@testable import TouchbarCustomizations

final class LauncherWidgetTests: XCTestCase {

    private var locator: FakeAppLocator!
    private var center: NotificationCenter!
    private var workspaceCenter: NotificationCenter!
    private var store: LauncherStore!
    private var opened: [String?] = []

    override func setUp() {
        super.setUp()
        _ = makeIsolatedDefaults(for: self)
        locator = FakeAppLocator()
        locator.urls = [
            "com.example.a": URL(fileURLWithPath: "/Applications/Alpha.app"),
            "com.example.c": URL(fileURLWithPath: "/Applications/Gamma.app")
        ]
        center = NotificationCenter()
        workspaceCenter = NotificationCenter()
        store = LauncherStore(locator: locator, notificationCenter: center)
        opened = []
    }

    private func makeWidget() -> LauncherWidget {
        // Its own icon cache: the fake paths never reach the app's shared one.
        return LauncherWidget(store: store, notificationCenter: center, workspaceCenter: workspaceCenter,
                              iconCache: LauncherIconCache(modificationStamp: { _ in nil }),
                              openWidgetsManager: { [unowned self] in self.opened.append($0) })
    }

    func testLabelledLauncher() {
        XCTAssertEqual(makeWidget().customizationLabel, "Launcher")
    }

    func testOneButtonPerResolvableApp() {
        ["com.example.a", "com.example.b", "com.example.c"].forEach(store.add)
        let widget = makeWidget()
        XCTAssertEqual(widget.buttons.map(\.app.bundleIdentifier), ["com.example.a", "com.example.c"])
        XCTAssertEqual(widget.buttons.map { $0.accessibilityLabel() }, ["Alpha", "Gamma"])
        XCTAssertNil(widget.addAppsButton)
        for button in widget.buttons {
            XCTAssertFalse(button.isBordered)
            XCTAssertEqual(button.intrinsicContentSize, NSSize(width: 28, height: 30))
            // The icon fills the top 28 pt; the 2 pt dot sits under it, on the bottom edge.
            XCTAssertEqual(button.iconView.frame, NSRect(x: 0, y: 2, width: 28, height: 28))
            XCTAssertEqual(button.iconView.image?.size, NSSize(width: 28, height: 28))
            XCTAssertEqual(button.runningDot.frame, NSRect(x: 13, y: 0, width: 2, height: 2))
            XCTAssertTrue(button.bounds.contains(button.runningDot.frame))
            XCTAssertFalse(button.runningDot.frame.intersects(button.iconView.frame), "the dot is not covered by the icon")
        }
    }

    func testRunningDotIsVisibleUnderTheIcon() throws {
        store.add("com.example.a")
        locator.running = ["com.example.a"]
        let widget = makeWidget()
        let button = try XCTUnwrap(widget.buttons.first)
        XCTAssertFalse(button.runningDot.isHidden)
        XCTAssertEqual(button.runningDot.layer?.backgroundColor, Palette.red.cgColor)
        XCTAssertTrue(button.bounds.contains(button.runningDot.frame))
        XCTAssertEqual(button.runningDot.frame.minY, 0)
        XCTAssertEqual(button.subviews.last, button.runningDot, "drawn above the icon")
    }

    /// Eight icons at 28 pt, 8 pt apart, with nothing at the ends: 280 pt.
    func testEightAppsFitIn280Points() {
        locator.urls = [:]
        for index in 0..<8 {
            let id = "com.example.app\(index)"
            locator.urls[id] = URL(fileURLWithPath: "/Applications/App\(index).app")
            store.add(id)
        }
        let widget = makeWidget()
        XCTAssertEqual(widget.buttons.count, 8)
        widget.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(widget.view.fittingSize.width, 280)
    }

    func testTapOpensApp() throws {
        store.add("com.example.a")
        let widget = makeWidget()
        let posted = expectation(forNotification: .launcherDidOpenApp, object: nil, notificationCenter: center) { note in
            note.object as? String == "com.example.a"
        }
        let button = try XCTUnwrap(widget.buttons.first)
        button.performClick(nil)
        wait(for: [posted], timeout: 1)
        XCTAssertEqual(locator.opened, [URL(fileURLWithPath: "/Applications/Alpha.app")])
    }

    func testRunningDot() {
        ["com.example.a", "com.example.c"].forEach(store.add)
        locator.running = ["com.example.a"]
        let widget = makeWidget()
        XCTAssertFalse(widget.buttons[0].runningDot.isHidden)
        XCTAssertTrue(widget.buttons[1].runningDot.isHidden)
        XCTAssertEqual(widget.buttons[0].runningDot.layer?.backgroundColor, Palette.red.cgColor)
    }

    func testRunningDotFollowsLaunchAndTerminate() {
        store.add("com.example.a")
        let widget = makeWidget()
        XCTAssertTrue(widget.buttons[0].runningDot.isHidden)
        locator.running = ["com.example.a"]
        workspaceCenter.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        XCTAssertFalse(widget.buttons[0].runningDot.isHidden)
        locator.running = []
        workspaceCenter.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        XCTAssertTrue(widget.buttons[0].runningDot.isHidden)
    }

    func testEmptyShowsAddApps() throws {
        let widget = makeWidget()
        XCTAssertTrue(widget.buttons.isEmpty)
        let button = try XCTUnwrap(widget.addAppsButton)
        XCTAssertEqual(button.accessibilityLabel(), "Add apps")
        XCTAssertFalse(button.isBordered)
        XCTAssertNotNil(button.image)
        button.performClick(nil)
        XCTAssertEqual(opened, [BuiltInWidgets.launcherIdentifier])
    }

    func testReleasedWidgetStopsObserving() {
        store.add("com.example.a")
        weak var released: LauncherWidget?
        autoreleasepool {
            var widget: LauncherWidget? = makeWidget()
            released = widget
            widget = nil
        }
        XCTAssertNil(released)
        workspaceCenter.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
    }

    func testRegistered() throws {
        let prefix = [BuiltInWidgets.escIdentifier, BuiltInWidgets.launcherIdentifier]
        XCTAssertEqual(BuiltInWidgets.launcherIdentifier, "com.garycharbel.touchbar-customizations.launcher")
        XCTAssertEqual(Array(BuiltInWidgets.all.map(\.bundleIdentifier).prefix(2)), prefix)
        let info = try XCTUnwrap(BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.launcherIdentifier })
        XCTAssertTrue(info.principalClass is LauncherWidget.Type)
        XCTAssertEqual(info.name, "Launcher")
        let touchBar = try XCTUnwrap(RowTouchBarController().makeTouchBar())
        XCTAssertEqual(Array(touchBar.defaultItemIdentifiers.map(\.rawValue).prefix(2)), prefix)
    }

}
