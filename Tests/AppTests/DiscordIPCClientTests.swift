//
//  DiscordIPCClientTests.swift
//  AppTests
//
//  Which socket file the client may connect to. Only paths and file checks: no test
//  opens a socket, and the client itself refuses to connect under XCTest.
//

import XCTest
@testable import TouchbarCustomizations

final class DiscordIPCClientTests: XCTestCase {

	private let temp = NSTemporaryDirectory()
	private let me = getuid()

	/// A file-info lookup that reports `info` for every path.
	private func fake(_ info: DiscordIPCClient.FileInfo?) -> (String) -> DiscordIPCClient.FileInfo? {
		return { _ in info }
	}

	private func inTemp(_ name: String) -> String {
		return (temp as NSString).appendingPathComponent(name)
	}

	func testOwnSocketInTempFolderIsAccepted() {
		let socket = DiscordIPCClient.FileInfo(isSocket: true, ownerID: me)
		XCTAssertTrue(DiscordIPCClient.isAcceptable(path: inTemp("discord-ipc-0"), tempDirectory: temp,
													uid: me, info: fake(socket)))
		XCTAssertTrue(DiscordIPCClient.isAcceptable(path: inTemp("discord-ipc-9"), tempDirectory: temp,
													uid: me, info: fake(socket)))
	}

	func testSocketOutsideTempFolderIsRefused() {
		let socket = DiscordIPCClient.FileInfo(isSocket: true, ownerID: me)
		let outside = ["/tmp/discord-ipc-0", "/var/run/discord-ipc-0", inTemp("sub/discord-ipc-0"),
					   inTemp("../discord-ipc-0"), NSHomeDirectory() + "/discord-ipc-0"]
		for path in outside {
			XCTAssertFalse(DiscordIPCClient.isAcceptable(path: path, tempDirectory: temp, uid: me, info: fake(socket)), path)
		}
		for name in ["discord-ipc-10", "discord-ipc-", "discord-ipc-a", "other-ipc-0", "discord-ipc-0x"] {
			XCTAssertFalse(DiscordIPCClient.isAcceptable(path: inTemp(name), tempDirectory: temp, uid: me,
														 info: fake(socket)), name)
		}
	}

	func testSocketOwnedByOtherUserIsRefused() {
		let theirs = DiscordIPCClient.FileInfo(isSocket: true, ownerID: me + 1)
		XCTAssertFalse(DiscordIPCClient.isAcceptable(path: inTemp("discord-ipc-0"), tempDirectory: temp,
													 uid: me, info: fake(theirs)))
		let root = DiscordIPCClient.FileInfo(isSocket: true, ownerID: 0)
		XCTAssertFalse(DiscordIPCClient.isAcceptable(path: inTemp("discord-ipc-0"), tempDirectory: temp,
													 uid: me, info: fake(root)))
	}

	func testNonSocketFileIsRefused() throws {
		// A real regular file in a temp folder of its own, checked with the real lstat.
		let folder = (temp as NSString).appendingPathComponent("tbc-ipc-test-\(UUID().uuidString)")
		try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
		defer { try? FileManager.default.removeItem(atPath: folder) }
		let path = (folder as NSString).appendingPathComponent("discord-ipc-0")
		XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data("x".utf8)))
		let info = try XCTUnwrap(DiscordIPCClient.fileInfo(atPath: path))
		XCTAssertFalse(info.isSocket)
		XCTAssertEqual(info.ownerID, me)
		XCTAssertFalse(DiscordIPCClient.isAcceptable(path: path, tempDirectory: folder, uid: me,
													 info: DiscordIPCClient.fileInfo(atPath:)))
		XCTAssertNil(DiscordIPCClient.findSocket(tempDirectory: folder, uid: me))
		// A symlink named like the socket is not followed.
		let link = (folder as NSString).appendingPathComponent("discord-ipc-1")
		try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: path)
		XCTAssertFalse(try XCTUnwrap(DiscordIPCClient.fileInfo(atPath: link)).isSocket)
		// Missing files are refused too.
		XCTAssertNil(DiscordIPCClient.fileInfo(atPath: (folder as NSString).appendingPathComponent("discord-ipc-2")))
		XCTAssertFalse(DiscordIPCClient.isAcceptable(path: path, tempDirectory: folder, uid: me, info: fake(nil)))
	}

	func testFindSocketTakesTheFirstAcceptableNumber() {
		var asked: [String] = []
		let found = DiscordIPCClient.findSocket(tempDirectory: temp, uid: me) { path in
			asked.append((path as NSString).lastPathComponent)
			return path.hasSuffix("-3") ? DiscordIPCClient.FileInfo(isSocket: true, ownerID: self.me) : nil
		}
		XCTAssertEqual(found.map { ($0 as NSString).lastPathComponent }, "discord-ipc-3")
		XCTAssertEqual(asked, ["discord-ipc-0", "discord-ipc-1", "discord-ipc-2", "discord-ipc-3"])
	}

	/// Under XCTest the client never opens a socket.
	func testClientIsInertUnderTests() {
		let client = DiscordIPCClient()
		XCTAssertTrue(client.isInert)
		XCTAssertFalse(client.open())
		XCTAssertFalse(client.isOpen)
		XCTAssertFalse(client.send(DiscordIPCFrame(opcode: .frame, payload: Data("{}".utf8))))
		client.close()
	}

}
