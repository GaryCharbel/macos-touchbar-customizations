//
//  LauncherPreferencesTests.swift
//  AppTests
//

import XCTest
@testable import TouchbarCustomizations

final class LauncherPreferencesTests: XCTestCase {

    private var locator: FakeAppLocator!
    private var store: LauncherStore!
    private var tempDirectory: URL!

    override func setUp() {
        super.setUp()
        _ = makeIsolatedDefaults(for: self)
        locator = FakeAppLocator()
        locator.urls = [
            "com.example.a": URL(fileURLWithPath: "/Applications/Alpha.app"),
            "com.example.b": URL(fileURLWithPath: "/Applications/Beta.app"),
            "com.example.c": URL(fileURLWithPath: "/Applications/Gamma.app")
        ]
        store = LauncherStore(locator: locator, notificationCenter: NotificationCenter())
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tbc-launcher-prefs-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDirectory)
        super.tearDown()
    }

    private func makePane() -> LauncherPreferencesViewController {
        let pane = LauncherPreferencesViewController()
        pane.store = store
        _ = pane.view
        return pane
    }

    /// A minimal `.app` folder with an Info.plist holding the bundle identifier.
    private func makeApp(named name: String, identifier: String) throws -> URL {
        let app = tempDirectory.appendingPathComponent("\(name).app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": identifier]
        try (plist as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
        return app
    }

    func testLauncherInfoHasPreferences() {
        let launcher = BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.launcherIdentifier }
        let esc = BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.escIdentifier }
        XCTAssertEqual(launcher?.hasPreferences, true)
        XCTAssertEqual(esc?.hasPreferences, false)
    }

    func testNibNameIsLauncherPreferences() {
        XCTAssertEqual(LauncherPreferencesViewController.nibName, "LauncherPreferences")
    }

    func testRowsMirrorStore() {
        ["com.example.a", "com.example.b", "com.example.c"].forEach { store.add($0) }
        XCTAssertEqual(makePane().numberOfRows, 3)
    }

    func testAddFromURLs() throws {
        let one = try makeApp(named: "One", identifier: "com.example.one")
        let two = try makeApp(named: "Two", identifier: "com.example.two")
        let pane = makePane()
        pane.add(urls: [one, two])
        XCTAssertEqual(store.bundleIdentifiers, ["com.example.one", "com.example.two"])
        XCTAssertEqual(pane.numberOfRows, 2)
    }

    func testNonAppURLIgnored() throws {
        let file = tempDirectory.appendingPathComponent("notes.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        let folder = tempDirectory.appendingPathComponent("Plain")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pane = makePane()
        pane.add(urls: [file, folder])
        XCTAssertEqual(store.bundleIdentifiers, [])
    }

    func testDropReorders() {
        func order(after from: Int, insertionIndex: Int) -> [String] {
            let s = LauncherStore(locator: locator, notificationCenter: NotificationCenter())
            Preferences[.launcherApps] = ["com.example.a", "com.example.b", "com.example.c"]
            let pane = LauncherPreferencesViewController()
            pane.store = s
            _ = pane.view
            pane.moveRow(from: from, toInsertionIndex: insertionIndex)
            return s.bundleIdentifiers
        }
        let a = "com.example.a", b = "com.example.b", c = "com.example.c"
        XCTAssertEqual(order(after: 0, insertionIndex: 3), [b, c, a])
        XCTAssertEqual(order(after: 2, insertionIndex: 0), [c, a, b])
        XCTAssertEqual(order(after: 1, insertionIndex: 1), [a, b, c])
        XCTAssertEqual(order(after: 1, insertionIndex: 2), [a, b, c])
    }

    func testResetEmpties() {
        ["com.example.a", "com.example.b"].forEach { store.add($0) }
        let pane = makePane()
        pane.reset()
        XCTAssertEqual(store.bundleIdentifiers, [])
        XCTAssertEqual(pane.numberOfRows, 0)
    }

    func testMissingAppLabelled() {
        store.add("com.example.a")
        store.add("com.example.gone")
        let pane = makePane()
        XCTAssertNil(pane.statusText(at: 0))
        XCTAssertEqual(pane.statusText(at: 1), "MISSING")
    }

    func testPasteboardTypeIsRowType() {
        XCTAssertEqual(LauncherPreferencesViewController.rowPasteboardType.rawValue,
                       "com.garycharbel.touchbar-customizations.launcher-row")
    }
}
