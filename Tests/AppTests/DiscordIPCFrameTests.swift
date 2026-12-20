//
//  DiscordIPCFrameTests.swift
//  AppTests
//
//  The local-RPC frame codec: `<u32 LE op><u32 LE len><JSON>`. Pure bytes, no socket.
//

import XCTest
@testable import TouchbarCustomizations

final class DiscordIPCFrameTests: XCTestCase {

	func testOpcodes() {
		XCTAssertEqual(DiscordIPCOpcode.handshake.rawValue, 0)
		XCTAssertEqual(DiscordIPCOpcode.frame.rawValue, 1)
		XCTAssertEqual(DiscordIPCOpcode.close.rawValue, 2)
		XCTAssertEqual(DiscordIPCOpcode.ping.rawValue, 3)
		XCTAssertEqual(DiscordIPCOpcode.pong.rawValue, 4)
		XCTAssertEqual(DiscordIPCFrame.maxPayloadBytes, 64 * 1024)
	}

	func testEncodesLittleEndianHeader() throws {
		let frame = DiscordIPCFrame(opcode: .frame, payload: Data("{}".utf8))
		let bytes = try XCTUnwrap(frame.encoded())
		XCTAssertEqual(Array(bytes), [1, 0, 0, 0, 2, 0, 0, 0, 0x7B, 0x7D])
	}

	func testRoundTrip() throws {
		let frame = DiscordIPCFrame(opcode: .handshake, payload: Data(#"{"v":1}"#.utf8))
		let bytes = try XCTUnwrap(frame.encoded())
		guard case let .frame(decoded, consumed) = DiscordIPCFrame.decode(bytes) else {
			return XCTFail("not decoded")
		}
		XCTAssertEqual(decoded, frame)
		XCTAssertEqual(consumed, bytes.count)
	}

	func testPartialInputNeedsMore() throws {
		let bytes = try XCTUnwrap(DiscordIPCFrame(opcode: .frame, payload: Data("{\"a\":1}".utf8)).encoded())
		XCTAssertEqual(DiscordIPCFrame.decode(Data()), .needMore)
		XCTAssertEqual(DiscordIPCFrame.decode(bytes.prefix(5)), .needMore)
		XCTAssertEqual(DiscordIPCFrame.decode(bytes.prefix(bytes.count - 1)), .needMore)
	}

	func testTwoFramesInOneBuffer() throws {
		let first = try XCTUnwrap(DiscordIPCFrame(opcode: .ping, payload: Data("1".utf8)).encoded())
		let second = try XCTUnwrap(DiscordIPCFrame(opcode: .frame, payload: Data("2".utf8)).encoded())
		guard case let .frame(decoded, consumed) = DiscordIPCFrame.decode(first + second) else {
			return XCTFail("not decoded")
		}
		XCTAssertEqual(decoded.opcode, .ping)
		XCTAssertEqual(consumed, first.count)
	}

	func testOversizedLengthIsInvalid() {
		var header = Data([1, 0, 0, 0])
		withUnsafeBytes(of: UInt32(64 * 1024 + 1).littleEndian) { header.append(contentsOf: $0) }
		XCTAssertEqual(DiscordIPCFrame.decode(header), .invalid)
		let big = DiscordIPCFrame(opcode: .frame, payload: Data(count: 64 * 1024 + 1))
		XCTAssertNil(big.encoded())
		let max = DiscordIPCFrame(opcode: .frame, payload: Data(count: 64 * 1024))
		XCTAssertNotNil(max.encoded())
	}

	func testUnknownOpcodeIsInvalid() {
		XCTAssertEqual(DiscordIPCFrame.decode(Data([9, 0, 0, 0, 0, 0, 0, 0])), .invalid)
	}

	/// A frame may carry a token (AUTHENTICATE): its descriptions never show the payload.
	func testDescriptionHidesPayload() {
		let frame = DiscordIPCFrame(opcode: .frame, payload: Data(#"{"access_token":"SECRET-TOKEN-1"}"#.utf8))
		for text in [String(describing: frame), String(reflecting: frame), frame.debugDescription, dumped(frame)] {
			XCTAssertFalse(text.contains("SECRET-TOKEN-1"), text)
		}
	}

}

/// What `dump` prints for `value`.
func dumped<T>(_ value: T) -> String {
	var text = ""
	dump(value, to: &text)
	return text
}
