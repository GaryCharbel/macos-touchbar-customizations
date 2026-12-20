//
//  BrandingTests.swift
//  AppTests
//

import XCTest
@testable import TouchbarCustomizations

final class BrandingTests: XCTestCase {

	private static let creditLine = "Based on Pock by Pierluigi Galdi (MIT)."

	func testBundleIdentifier() {
		XCTAssertEqual(Bundle.main.bundleIdentifier, "com.garycharbel.touchbar-customizations")
	}

	func testDisplayName() {
		let info = Bundle.main.infoDictionary ?? [:]
		XCTAssertEqual(info["CFBundleName"] as? String, "Touchbar Customizations")
		if let display = info["CFBundleDisplayName"] as? String {
			XCTAssertEqual(display, "Touchbar Customizations")
		}
	}

	func testNoPockInLocalizedStrings() throws {
		let urls = Bundle.main.urls(forResourcesWithExtension: "strings", subdirectory: nil, localization: "en") ?? []
		XCTAssertFalse(urls.isEmpty, "No en.lproj .strings files found in the app bundle")
		for url in urls {
			let table = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String], "Unreadable \(url.lastPathComponent)")
			for (key, value) in table where value != Self.creditLine {
				XCTAssertFalse(value.lowercased().contains("pock"), "\(url.lastPathComponent) key \(key) shows \"pock\": \(value)")
			}
		}
	}

	func testCreditsShipInBundleWithCreditLine() throws {
		let url = try XCTUnwrap(Bundle.main.url(forResource: "Credits", withExtension: "rtf"))
		let text = try NSAttributedString(url: url, options: [:], documentAttributes: nil).string
		XCTAssertTrue(text.contains(Self.creditLine))
		XCTAssertFalse(text.contains("http://") || text.contains("https://"))
	}

	/// Pock's cube and widget icons are gone from the built asset catalog. The folder names,
	/// the app icon's sizes and the xib labels are checked by scripts/tests/gates.sh
	/// (tests never read repo files).
	func testNoPockAssetNames() {
		for name in ["pock-inner-icon", "pock-app-icon", "widget-icon"] {
			XCTAssertNil(NSImage(named: name), "\(name) still ships")
		}
	}

	func testCopyrightIsNotPocks() {
		let copyright = Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String ?? ""
		XCTAssertTrue(copyright.contains("Gary"), copyright)
		XCTAssertFalse(copyright.contains("2021"), copyright)
		XCTAssertFalse(copyright.contains("© 2021 Pierluigi Galdi"), copyright)
		XCTAssertFalse(copyright.lowercased().contains("all rights reserved"), copyright)
	}
}
