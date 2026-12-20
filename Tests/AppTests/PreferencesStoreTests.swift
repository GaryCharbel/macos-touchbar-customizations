//
//  PreferencesStoreTests.swift
//  AppTests
//

import XCTest
@testable import TouchbarCustomizations

final class PreferencesStoreTests: XCTestCase {

    private var standardBefore: [String]?

    override func setUp() {
        super.setUp()
        standardBefore = UserDefaults.standard.object(forKey: Preferences.Keys.launcherApps.rawValue) as? [String]
    }

    /// Runs after the `makeIsolatedDefaults` teardown block.
    override func tearDown() {
        XCTAssertTrue(Preferences.store === UserDefaults.standard)
        let standardAfter = UserDefaults.standard.object(forKey: Preferences.Keys.launcherApps.rawValue) as? [String]
        XCTAssertEqual(standardAfter, standardBefore)
        super.tearDown()
    }

    func testWritesGoToTheInjectedStore() {
        let store = makeIsolatedDefaults(for: self)
        Preferences[.launcherApps] = ["x"]
        XCTAssertEqual(store.object(forKey: Preferences.Keys.launcherApps.rawValue) as? [String], ["x"])
        XCTAssertEqual(Preferences[.launcherApps] as [String], ["x"])
        XCTAssertEqual(UserDefaults.standard.object(forKey: Preferences.Keys.launcherApps.rawValue) as? [String],
                       standardBefore)
    }

    func testLauncherAppsDefaultsToEmpty() {
        _ = makeIsolatedDefaults(for: self)
        XCTAssertEqual(Preferences[.launcherApps] as [String], [])
    }

    /// An unknown stored string (a newer or older build, a hand edit) falls back to the
    /// default instead of trapping on launch.
    func testUnknownStoredLayoutFallsBackToTheDefault() {
        let store = makeIsolatedDefaults(for: self)
        store.set("diagonal", forKey: Preferences.Keys.layoutStyle.rawValue)
        XCTAssertEqual(Preferences[.layoutStyle] as LayoutStyle, .fullWidth)
    }

    /// Gary, 2026-12-19: a fresh install starts in Full width.
    func testFreshInstallStartsInFullWidth() {
        _ = makeIsolatedDefaults(for: self)
        XCTAssertEqual(Preferences[.layoutStyle] as LayoutStyle, .fullWidth)
    }

    /// An existing install keeps the layout it chose.
    func testStoredWithControlStripIsKept() {
        let store = makeIsolatedDefaults(for: self)
        store.set(LayoutStyle.withControlStrip.rawValue, forKey: Preferences.Keys.layoutStyle.rawValue)
        XCTAssertEqual(Preferences[.layoutStyle] as LayoutStyle, .withControlStrip)
    }

    func testUnknownStoredPresentationModeFallsBackToTheDefault() {
        let store = makeIsolatedDefaults(for: self)
        store.set("sideways", forKey: Preferences.Keys.userDefinedPresentationMode.rawValue)
        XCTAssertEqual(Preferences[.userDefinedPresentationMode] as PresentationMode, .undefined)
    }

}
