//
//  SavedRowMigrationTests.swift
//  AppTests
//
//  A row saved empty by an earlier build is replaced with the defaults, once (#14).
//

import XCTest
@testable import TouchbarCustomizations

final class SavedRowMigrationTests: XCTestCase {

	private let rowKey = RowBudget.savedRowKey
	private let flagKey = SavedRowMigration.doneKey

	func testEmptyRowWithoutFlagIsRemovedAndFlagSet() {
		let store = InMemoryPreferences()
		store.set(["CurrentItems": [String]()], forKey: rowKey)
		SavedRowMigration.run(in: store)
		XCTAssertNil(store.object(forKey: rowKey))
		XCTAssertEqual(store.object(forKey: flagKey) as? Bool, true)
	}

	func testEmptyRowWithFlagIsKept() {
		let store = InMemoryPreferences()
		store.set(["CurrentItems": [String]()], forKey: rowKey)
		store.set(true, forKey: flagKey)
		SavedRowMigration.run(in: store)
		XCTAssertEqual(RowBudget.savedRow(in: store), [])
	}

	func testNonEmptyRowIsUntouchedAndFlagSet() {
		let store = InMemoryPreferences()
		let items = ["a", "b"]
		store.set(["CurrentItems": items], forKey: rowKey)
		SavedRowMigration.run(in: store)
		XCTAssertEqual(RowBudget.savedRow(in: store), items)
		XCTAssertEqual(store.object(forKey: flagKey) as? Bool, true)
	}

	func testMissingRowWritesOnlyTheFlag() {
		let store = InMemoryPreferences()
		SavedRowMigration.run(in: store)
		XCTAssertEqual(Set(store.values.keys), [flagKey])
	}

	func testRowEmptiedLaterStaysEmpty() {
		let store = InMemoryPreferences()
		SavedRowMigration.run(in: store)
		store.set(["CurrentItems": [String]()], forKey: rowKey)
		SavedRowMigration.run(in: store)
		XCTAssertEqual(RowBudget.savedRow(in: store), [])
	}
}
