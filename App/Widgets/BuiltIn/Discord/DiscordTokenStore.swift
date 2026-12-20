//
//  DiscordTokenStore.swift
//  Touchbar Customizations
//
//  Where the Discord voice-status tokens live: one generic password in the
//  login Keychain, this device only, readable after first unlock. Never in defaults,
//  logs or crash output. Turning the switch off deletes it. The app never reads any
//  Keychain item or file that belongs to Discord.
//

import Foundation
import Security

protocol TokenStoring: AnyObject {
	func load() -> DiscordTokens?
	/// Replaces the stored tokens. Returns false when they could not be stored.
	@discardableResult
	func save(_ tokens: DiscordTokens) -> Bool
	func delete()
}

final class DiscordTokenStore: TokenStoring {

	static let service = "com.garycharbel.touchbar-customizations.discord"
	static let defaultAccount = "voice-status"
	static let accessibility = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

	/// The app's store. Under XCTest it is inert: it never touches the Keychain.
	static let shared = DiscordTokenStore(account: defaultAccount, isInert: AppDelegate.isRunningTests)

	let account: String
	let isInert: Bool

	init(account: String = DiscordTokenStore.defaultAccount, isInert: Bool) {
		self.account = account
		self.isInert = isInert
	}

	/// The attributes that find this store's one item.
	var itemQuery: [String: Any] {
		return [
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: DiscordTokenStore.service,
			kSecAttrAccount as String: account
		]
	}

	func load() -> DiscordTokens? {
		guard !isInert else {
			return nil
		}
		var query = itemQuery
		query[kSecReturnData as String] = true
		query[kSecMatchLimit as String] = kSecMatchLimitOne
		var result: CFTypeRef?
		guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
			return nil
		}
		return DiscordTokenStore.decode(data)
	}

	@discardableResult
	func save(_ tokens: DiscordTokens) -> Bool {
		guard !isInert, let data = DiscordTokenStore.encode(tokens) else {
			return false
		}
		let update: [String: Any] = [
			kSecValueData as String: data,
			kSecAttrAccessible as String: DiscordTokenStore.accessibility
		]
		let status = SecItemUpdate(itemQuery as CFDictionary, update as CFDictionary)
		if status == errSecSuccess {
			return true
		}
		guard status == errSecItemNotFound else {
			return false
		}
		var add = itemQuery
		add.merge(update) { _, new in new }
		add[kSecAttrLabel as String] = "Touchbar Customizations Discord sign-in"
		return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
	}

	func delete() {
		guard !isInert else {
			return
		}
		SecItemDelete(itemQuery as CFDictionary)
	}

	static func encode(_ tokens: DiscordTokens) -> Data? {
		return try? JSONEncoder().encode(tokens)
	}

	static func decode(_ data: Data) -> DiscordTokens? {
		return try? JSONDecoder().decode(DiscordTokens.self, from: data)
	}

}
