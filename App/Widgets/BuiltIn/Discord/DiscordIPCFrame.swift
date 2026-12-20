//
//  DiscordIPCFrame.swift
//  Touchbar Customizations
//
//  The frames of Discord's local RPC: `<u32 LE opcode><u32 LE length><JSON>`.
//  Pure bytes, no I/O. A payload may carry a token (AUTHENTICATE), so no description
//  of a frame shows its payload.
//

import Foundation

enum DiscordIPCOpcode: UInt32 {
	case handshake = 0
	case frame = 1
	case close = 2
	case ping = 3
	case pong = 4
}

struct DiscordIPCFrame: Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {

	/// Frames with a longer payload are refused both ways.
	static let maxPayloadBytes = 64 * 1024
	static let headerBytes = 8

	enum Decoded: Equatable {
		/// A whole frame, and how many bytes of the input it used.
		case frame(DiscordIPCFrame, consumed: Int)
		/// The input ends before the frame does.
		case needMore
		/// An unknown opcode or a length over `maxPayloadBytes`: the stream can't be trusted.
		case invalid
	}

	let opcode: DiscordIPCOpcode
	let payload: Data

	/// The frame's bytes, or nil when the payload is too long.
	func encoded() -> Data? {
		guard payload.count <= DiscordIPCFrame.maxPayloadBytes else {
			return nil
		}
		var data = Data(capacity: DiscordIPCFrame.headerBytes + payload.count)
		withUnsafeBytes(of: opcode.rawValue.littleEndian) { data.append(contentsOf: $0) }
		withUnsafeBytes(of: UInt32(payload.count).littleEndian) { data.append(contentsOf: $0) }
		data.append(payload)
		return data
	}

	/// Reads the first frame at the start of `buffer`.
	static func decode(_ buffer: Data) -> Decoded {
		let bytes = [UInt8](buffer.prefix(headerBytes))
		guard bytes.count == headerBytes else {
			return .needMore
		}
		let rawOpcode = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
		let length = UInt32(bytes[4]) | UInt32(bytes[5]) << 8 | UInt32(bytes[6]) << 16 | UInt32(bytes[7]) << 24
		guard let opcode = DiscordIPCOpcode(rawValue: rawOpcode), length <= UInt32(maxPayloadBytes) else {
			return .invalid
		}
		let total = headerBytes + Int(length)
		guard buffer.count >= total else {
			return .needMore
		}
		let start = buffer.startIndex + headerBytes
		let payload = Data(buffer[start..<(start + Int(length))])
		return .frame(DiscordIPCFrame(opcode: opcode, payload: payload), consumed: total)
	}

	var description: String { return "DiscordIPCFrame(\(opcode), \(payload.count) bytes)" }
	var debugDescription: String { return description }
	var customMirror: Mirror { return Mirror(self, children: ["opcode": opcode], displayStyle: .struct) }

}
