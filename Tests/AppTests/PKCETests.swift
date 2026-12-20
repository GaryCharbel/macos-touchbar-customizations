//
//  PKCETests.swift
//  AppTests
//
//  PKCE (RFC 7636) for the Discord sign-in: S256 only, verifier from secure random bytes.
//

import XCTest
@testable import TouchbarCustomizations

final class PKCETests: XCTestCase {

	/// RFC 7636, appendix B.
	func testRFC7636AppendixBVector() {
		let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
		XCTAssertEqual(PKCE.challenge(for: verifier), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
		XCTAssertEqual(PKCE.method, "S256")
	}

	func testMadeVerifierIsValid() throws {
		let pkce = try XCTUnwrap(PKCE.make())
		XCTAssertTrue((43...128).contains(pkce.verifier.count))
		XCTAssertTrue(PKCE.isValidVerifier(pkce.verifier))
		XCTAssertEqual(pkce.challenge, PKCE.challenge(for: pkce.verifier))
		XCTAssertFalse(pkce.challenge.contains("="))
	}

	func testVerifiersDiffer() throws {
		let a = try XCTUnwrap(PKCE.make())
		let b = try XCTUnwrap(PKCE.make())
		XCTAssertNotEqual(a.verifier, b.verifier)
	}

	func testVerifierRules() {
		XCTAssertFalse(PKCE.isValidVerifier(String(repeating: "a", count: 42)))
		XCTAssertTrue(PKCE.isValidVerifier(String(repeating: "a", count: 43)))
		XCTAssertTrue(PKCE.isValidVerifier(String(repeating: "a", count: 128)))
		XCTAssertFalse(PKCE.isValidVerifier(String(repeating: "a", count: 129)))
		XCTAssertFalse(PKCE.isValidVerifier(String(repeating: "a", count: 42) + "+"))
		XCTAssertTrue(PKCE.isValidVerifier(String(repeating: "a", count: 39) + "-._~"))
	}

	func testDescriptionHidesVerifier() throws {
		let pkce = try XCTUnwrap(PKCE.make())
		for text in [String(describing: pkce), String(reflecting: pkce), pkce.debugDescription, dumped(pkce)] {
			XCTAssertFalse(text.contains(pkce.verifier), text)
		}
	}

}
