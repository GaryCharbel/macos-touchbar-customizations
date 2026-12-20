//
//  IsolatedDefaults.swift
//  AppTests
//
//  Tests never touch the real defaults, nor anything on disk: each test gets
//  its own in-memory store.
//

import XCTest
@testable import TouchbarCustomizations

/// A dictionary standing in for `UserDefaults`. Nothing is written to disk.
final class InMemoryPreferences: PreferencesStoring {
    private(set) var values: [String: Any] = [:]

    func object(forKey defaultName: String) -> Any? {
        return values[defaultName]
    }

    func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value
    }

    func removeObject(forKey defaultName: String) {
        values[defaultName] = nil
    }
}

/// Installs a fresh `InMemoryPreferences` as `Preferences.store`. A teardown block puts
/// `UserDefaults.standard` back.
func makeIsolatedDefaults(for test: XCTestCase) -> InMemoryPreferences {
    let store = InMemoryPreferences()
    Preferences.store = store
    test.addTeardownBlock {
        Preferences.store = UserDefaults.standard
    }
    return store
}
