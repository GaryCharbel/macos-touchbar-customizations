//
//  LauncherStoreTests.swift
//  AppTests
//

import XCTest
@testable import TouchbarCustomizations

/// Stands in for `NSWorkspace`: nothing is opened and no real app is looked up.
final class FakeAppLocator: AppLocating {
    var urls: [String: URL] = [:]
    var running: Set<String> = []
    private(set) var opened: [URL] = []

    func urlForApplication(withBundleIdentifier bundleIdentifier: String) -> URL? {
        return urls[bundleIdentifier]
    }

    func icon(forFile path: String) -> NSImage {
        return NSImage(size: NSSize(width: 64, height: 64))
    }

    func isRunning(bundleIdentifier: String) -> Bool {
        return running.contains(bundleIdentifier)
    }

    func openApplication(at url: URL) {
        opened.append(url)
    }
}

final class LauncherStoreTests: XCTestCase {

    private var locator: FakeAppLocator!
    private var center: NotificationCenter!
    private var store: LauncherStore!

    override func setUp() {
        super.setUp()
        _ = makeIsolatedDefaults(for: self)
        locator = FakeAppLocator()
        locator.urls = [
            "com.example.a": URL(fileURLWithPath: "/Applications/Alpha.app"),
            "com.example.b": URL(fileURLWithPath: "/Applications/Beta.app"),
            "com.example.c": URL(fileURLWithPath: "/Applications/Gamma.app")
        ]
        center = NotificationCenter()
        store = LauncherStore(locator: locator, notificationCenter: center)
    }

    func testStartsEmpty() {
        XCTAssertEqual(store.bundleIdentifiers, [])
        XCTAssertEqual(store.apps(), [])
    }

    func testAddIsIdempotentAndPersists() {
        store.add("com.example.a")
        store.add("com.example.a")
        XCTAssertEqual(store.bundleIdentifiers, ["com.example.a"])
        XCTAssertEqual(Preferences[.launcherApps] as [String], ["com.example.a"])
        XCTAssertEqual(LauncherStore(locator: locator, notificationCenter: center).bundleIdentifiers, ["com.example.a"])
    }

    func testAddPostsChangeAndRowReload() {
        let changed = expectation(forNotification: .launcherAppsDidChange, object: nil, notificationCenter: center)
        let reload = expectation(forNotification: .shouldReloadRow, object: nil, notificationCenter: center)
        store.add("com.example.a")
        wait(for: [changed, reload], timeout: 1)
    }

    func testRemove() {
        store.add("com.example.a")
        store.add("com.example.b")
        store.remove("com.example.a")
        XCTAssertEqual(store.bundleIdentifiers, ["com.example.b"])
        XCTAssertEqual(Preferences[.launcherApps] as [String], ["com.example.b"])
        store.remove("com.example.missing")
        XCTAssertEqual(store.bundleIdentifiers, ["com.example.b"])
    }

    func testMoveReorders() {
        ["com.example.a", "com.example.b", "com.example.c"].forEach(store.add)
        store.move(from: 0, to: 2)
        XCTAssertEqual(store.bundleIdentifiers, ["com.example.b", "com.example.c", "com.example.a"])
        XCTAssertEqual(Preferences[.launcherApps] as [String], ["com.example.b", "com.example.c", "com.example.a"])
    }

    func testMoveOutOfRangeChangesNothing() {
        ["com.example.a", "com.example.b"].forEach(store.add)
        store.move(from: 5, to: 0)
        store.move(from: 0, to: 9)
        store.move(from: -1, to: 0)
        XCTAssertEqual(store.bundleIdentifiers, ["com.example.a", "com.example.b"])
    }

    func testMissingAppIsSkippedNotRemoved() {
        ["com.example.a", "com.example.b", "com.example.c"].forEach(store.add)
        locator.urls["com.example.b"] = nil
        let apps = store.apps()
        XCTAssertEqual(apps.map(\.bundleIdentifier), ["com.example.a", "com.example.b", "com.example.c"])
        XCTAssertNil(apps[1].url)
        XCTAssertEqual(apps[0], LauncherApp(bundleIdentifier: "com.example.a", name: "Alpha",
                                            url: URL(fileURLWithPath: "/Applications/Alpha.app")))
        XCTAssertTrue(store.bundleIdentifiers.contains("com.example.b"))
    }

}
