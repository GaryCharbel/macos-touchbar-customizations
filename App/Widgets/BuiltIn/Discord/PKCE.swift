//
//  PKCE.swift
//  Touchbar Customizations
//
//  Proof Key for Code Exchange (RFC 7636), S256 only, for the Discord voice-status
//  sign-in: the app has no client secret. The verifier comes from secure
//  random bytes, lives in memory for one sign-in, and is never shown or logged.
//

import CryptoKit
import Foundation
import Security

struct PKCE: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {

	static let method = "S256"
	/// Random bytes behind a verifier: 32 bytes give the 43-character minimum.
	static let randomByteCount = 32

	let verifier: String
	let challenge: String

	/// A fresh verifier and its challenge, or nil when no secure random bytes are available.
	static func make() -> PKCE? {
		var bytes = [UInt8](repeating: 0, count: randomByteCount)
		defer { bytes.resetBytes(in: 0..<bytes.count) }
		guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
			return nil
		}
		let verifier = base64URL(Data(bytes))
		guard isValidVerifier(verifier) else {
			return nil
		}
		return PKCE(verifier: verifier, challenge: challenge(for: verifier))
	}

	/// BASE64URL(SHA256(ASCII(verifier))), without padding.
	static func challenge(for verifier: String) -> String {
		return base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
	}

	/// 43 to 128 characters from the unreserved set `[A-Z] [a-z] [0-9] - . _ ~`.
	static func isValidVerifier(_ verifier: String) -> Bool {
		guard (43...128).contains(verifier.utf8.count) else {
			return false
		}
		return verifier.utf8.allSatisfy { byte in
			switch byte {
			case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
				 UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "."),
				 UInt8(ascii: "_"), UInt8(ascii: "~"):
				return true
			default:
				return false
			}
		}
	}

	private static func base64URL(_ data: Data) -> String {
		return data.base64EncodedString()
			.replacingOccurrences(of: "+", with: "-")
			.replacingOccurrences(of: "/", with: "_")
			.replacingOccurrences(of: "=", with: "")
	}

	// The verifier is a secret until the sign-in ends: no description shows it.
	var description: String { return "PKCE(S256, verifier redacted)" }
	var debugDescription: String { return description }
	var customMirror: Mirror { return Mirror(self, children: [], displayStyle: .struct) }

}
