//
//  DiscordVoiceStateTests.swift
//  AppTests
//
//  Discord's own Touch Bar button labels, turned into the widget's state.
//

import XCTest
@testable import TouchbarCustomizations

final class DiscordVoiceStateTests: XCTestCase {

	private let call = ["Turn On Camera", "Disconnect"]

	func testParsesMuteLabels() {
		let live = DiscordVoiceState.parse(labels: call + ["Mute", "Deafen"])
		XCTAssertTrue(live.inCall)
		XCTAssertEqual(live.mic, .live)
		let muted = DiscordVoiceState.parse(labels: call + ["Unmute", "Deafen"])
		XCTAssertTrue(muted.inCall)
		XCTAssertEqual(muted.mic, .muted)
	}

	func testParsesDeafenLabels() {
		XCTAssertEqual(DiscordVoiceState.parse(labels: call + ["Mute", "Deafen"]).sound, .on)
		XCTAssertEqual(DiscordVoiceState.parse(labels: call + ["Unmute", "Undeafen"]).sound, .deafened)
	}

	func testNoDisconnectMeansNotInCall() {
		XCTAssertEqual(DiscordVoiceState.parse(labels: ["Mute", "Deafen"]), .notInCall)
		XCTAssertEqual(DiscordVoiceState.parse(labels: []), .notInCall)
		XCTAssertFalse(DiscordVoiceState.notInCall.inCall)
	}

	func testUnknownLabelsAreUnknown() {
		let german = DiscordVoiceState.parse(labels: ["Stummschalten", "Ton aus", "Trennen"])
		XCTAssertEqual(german, .notInCall)
		let mixed = DiscordVoiceState.parse(labels: ["Disconnect", "Stummschalten", "Ton aus"])
		XCTAssertTrue(mixed.inCall)
		XCTAssertEqual(mixed.mic, .unknown)
		XCTAssertEqual(mixed.sound, .unknown)
		// Labels match exactly: case and spacing count.
		let near = DiscordVoiceState.parse(labels: ["Disconnect", "mute", "Deafen "])
		XCTAssertEqual(near.mic, .unknown)
		XCTAssertEqual(near.sound, .unknown)
		// Two buttons for one kind can't be told apart: unknown, never a guess.
		XCTAssertEqual(DiscordVoiceState.parse(labels: ["Disconnect", "Mute", "Unmute", "Deafen"]).mic, .unknown)
	}

	/// While Discord comes to the front its row can read blank for a moment (spike,
	/// 2026-12-19): that is "unknown", not "not in a call".
	func testBlankLabelsAreUnknownNotNotInCall() {
		let blank = DiscordVoiceState.parse(labels: ["", "", ""], wasInCall: true)
		XCTAssertEqual(blank, .unknown)
		XCTAssertTrue(blank.inCall)
		XCTAssertEqual(blank.mic, .unknown)
		XCTAssertEqual(blank.sound, .unknown)
	}

	/// Blank means unknown only when every label is blank and a call was going on.
	func testBlankLabelsOutsideACallAreNotInCall() {
		XCTAssertEqual(DiscordVoiceState.parse(labels: ["", "", ""]), .notInCall)
		XCTAssertEqual(DiscordVoiceState.parse(labels: ["", "", ""], wasInCall: false), .notInCall)
		XCTAssertEqual(DiscordVoiceState.parse(labels: ["", "Mute", "Deafen"], wasInCall: true), .notInCall)
		XCTAssertEqual(DiscordVoiceState.parse(labels: [], wasInCall: true), .notInCall)
	}

	func testButtonKindsHaveExactlyTheirTwoLabels() {
		XCTAssertEqual(DiscordButtonKind.mute.labels, ["Mute", "Unmute"])
		XCTAssertEqual(DiscordButtonKind.deafen.labels, ["Deafen", "Undeafen"])
	}

}
