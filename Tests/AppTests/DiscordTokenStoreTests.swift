//
//  DiscordTokenStoreTests.swift
//  AppTests
//
//  The Discord tokens live only in the Keychain. These tests never touch it, except one
//  live round-trip that runs only when Gary sets TBC_KEYCHAIN_LIVE_TEST=1 by hand
//  (`TEST_RUNNER_TBC_KEYCHAIN_LIVE_TEST=1 xcodebuild -scheme AppTests test ...`); it uses
//  its own account and deletes its item. Otherwise it is skipped, and reported as skipped.
//

import Security
import XCTest
@testable import TouchbarCustomizations

/// Tokens in memory, for the session tests.
final class FakeTokenStore: TokenStoring {
	var tokens: DiscordTokens?
	private(set) var saveCount = 0
	private(set) var deleteCount = 0

	init(_ tokens: DiscordTokens? = nil) {
		self.tokens = tokens
	}

	func load() -> DiscordTokens? {
		return tokens
	}

	func save(_ tokens: DiscordTokens) -> Bool {
		saveCount += 1
		self.tokens = tokens
		return true
	}

	func delete() {
		deleteCount += 1
		tokens = nil
	}
}

final class DiscordTokenStoreTests: XCTestCase {

	private let sample = DiscordTokens(accessToken: "ACCESS-abc", refreshToken: "REFRESH-def",
									   expiresAt: Date(timeIntervalSince1970: 2_000_000))

	func testKeychainItemAttributes() {
		XCTAssertEqual(DiscordTokenStore.service, "com.garycharbel.touchbar-customizations.discord")
		let query = DiscordTokenStore(account: "x", isInert: true).itemQuery
		XCTAssertEqual(query[kSecClass as String] as? String, kSecClassGenericPassword as String)
		XCTAssertEqual(query[kSecAttrService as String] as? String, "com.garycharbel.touchbar-customizations.discord")
		XCTAssertEqual(query[kSecAttrAccount as String] as? String, "x")
		XCTAssertEqual(DiscordTokenStore.accessibility as String, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
		XCTAssertNil(query[kSecAttrSynchronizable as String])
	}

	func testEncodingRoundTrip() throws {
		let data = try XCTUnwrap(DiscordTokenStore.encode(sample))
		XCTAssertEqual(DiscordTokenStore.decode(data), sample)
		XCTAssertNil(DiscordTokenStore.decode(Data("not json".utf8)))
	}

	/// The shared store is inert under XCTest: it never reads, writes or deletes a Keychain item.
	func testSharedStoreIsInertUnderTests() {
		let store = DiscordTokenStore.shared
		XCTAssertTrue(store.isInert)
		XCTAssertNil(store.load())
		XCTAssertFalse(store.save(sample))
		store.delete()
	}

	func testFakeStore() {
		let store = FakeTokenStore()
		XCTAssertNil(store.load())
		XCTAssertTrue(store.save(sample))
		XCTAssertEqual(store.load(), sample)
		store.delete()
		XCTAssertNil(store.load())
	}

	func testLiveKeychainRoundTrip() throws {
		try XCTSkipUnless(ProcessInfo.processInfo.environment["TBC_KEYCHAIN_LIVE_TEST"] == "1",
						  "Live Keychain round-trip: set TBC_KEYCHAIN_LIVE_TEST=1 to run it.")
		let store = DiscordTokenStore(account: "live-test", isInert: false)
		store.delete()
		defer { store.delete() }
		XCTAssertNil(store.load())
		XCTAssertTrue(store.save(sample))
		XCTAssertEqual(store.load(), sample)
		let newer = DiscordTokens(accessToken: "ACCESS-2", refreshToken: "REFRESH-2", expiresAt: Date(timeIntervalSince1970: 3))
		XCTAssertTrue(store.save(newer))
		XCTAssertEqual(store.load(), newer)
		store.delete()
		XCTAssertNil(store.load())
	}

}
