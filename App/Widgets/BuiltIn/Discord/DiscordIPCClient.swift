//
//  DiscordIPCClient.swift
//  Touchbar Customizations
//
//  The app's only socket: a Unix-domain stream socket to the local RPC that
//  the Discord app itself opens at `$TMPDIR/discord-ipc-N` (N 0–9). The file must be a
//  socket, directly inside the user's own temporary folder, owned by the current user;
//  anything else is refused. Frames are read on a background queue and delivered on
//  main. Nothing read here is stored or logged.
//
//  scripts/check.sh allows socket code in this file only, and no internet socket at all.
//

import Foundation

final class DiscordIPCClient: DiscordTransport {

	/// What `lstat` says about a path (symlinks are not followed).
	struct FileInfo: Equatable {
		let isSocket: Bool
		let ownerID: uid_t
	}

	static let socketNames = (0...9).map { "discord-ipc-\($0)" }

	var onFrame: ((DiscordIPCFrame) -> Void)?
	var onDisconnect: (() -> Void)?

	/// Under XCTest the client never opens a socket.
	let isInert: Bool
	/// Main thread only.
	private(set) var isOpen = false

	private let tempDirectory: String
	private let lock = NSLock()
	/// The connected descriptor, or -1. Guarded by `lock`; the reader closes it.
	private var descriptor: Int32 = -1
	/// Bumped on every open and close (main thread), so frames from an old connection are dropped.
	private var generation = 0
	/// Which connection `descriptor` belongs to; bumped on every open and close. Guarded by
	/// `lock`, so a queued write can tell its connection has gone.
	private var connectionID = 0
	private let readQueue = DispatchQueue(label: "touchbar-customizations-discord-ipc-read", qos: .utility)
	/// Writes happen here, in order, never on main.
	private let writeQueue = DispatchQueue(label: "touchbar-customizations-discord-ipc-write", qos: .utility)

	init(isInert: Bool = AppDelegate.isRunningTests, tempDirectory: String = NSTemporaryDirectory()) {
		self.isInert = isInert
		self.tempDirectory = tempDirectory
	}

	deinit {
		lock.lock()
		if descriptor >= 0 {
			shutdown(descriptor, SHUT_RDWR)
			descriptor = -1
		}
		lock.unlock()
	}

	// MARK: Finding the socket

	static func fileInfo(atPath path: String) -> FileInfo? {
		var info = stat()
		guard lstat(path, &info) == 0 else {
			return nil
		}
		return FileInfo(isSocket: (info.st_mode & S_IFMT) == S_IFSOCK, ownerID: info.st_uid)
	}

	/// `discord-ipc-0`…`9` directly inside `tempDirectory`, a socket, owned by `uid`.
	static func isAcceptable(path: String, tempDirectory: String, uid: uid_t,
							 info: (String) -> FileInfo?) -> Bool {
		let name = (path as NSString).lastPathComponent
		let folder = (path as NSString).deletingLastPathComponent
		guard socketNames.contains(name), resolved(folder) == resolved(tempDirectory),
			  let file = info(path), file.isSocket, file.ownerID == uid else {
			return false
		}
		return true
	}

	/// The first acceptable `discord-ipc-N`, or nil.
	static func findSocket(tempDirectory: String = NSTemporaryDirectory(), uid: uid_t = getuid(),
						   info: (String) -> FileInfo? = DiscordIPCClient.fileInfo(atPath:)) -> String? {
		for name in socketNames {
			let path = (tempDirectory as NSString).appendingPathComponent(name)
			if isAcceptable(path: path, tempDirectory: tempDirectory, uid: uid, info: info) {
				return path
			}
		}
		return nil
	}

	private static func resolved(_ path: String) -> String {
		return URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
	}

	// MARK: Connection

	/// Connects to Discord's socket. False when inert, already open, or no socket is there.
	func open() -> Bool {
		guard !isInert, !isOpen, let path = DiscordIPCClient.findSocket(tempDirectory: tempDirectory),
			  let connected = DiscordIPCClient.connect(to: path) else {
			return false
		}
		generation += 1
		lock.lock()
		descriptor = connected
		connectionID += 1
		lock.unlock()
		isOpen = true
		startReading(connected, generation: generation)
		return true
	}

	/// Queues one frame for writing on the client's write queue, so a slow Discord never
	/// blocks the main thread. False when closed or the frame is too long; a write that
	/// fails later ends the connection like any other socket error (the reader sees it).
	@discardableResult
	func send(_ frame: DiscordIPCFrame) -> Bool {
		guard !isInert, var bytes = frame.encoded() else {
			return false
		}
		lock.lock()
		let open = descriptor >= 0
		let connection = connectionID
		lock.unlock()
		guard open else {
			bytes.resetBytes(in: 0..<bytes.count)
			return false
		}
		writeQueue.async { [weak self] in
			self?.write(bytes, connection: connection)
			bytes.resetBytes(in: 0..<bytes.count)
		}
		return true
	}

	/// Writes `bytes` whole to the connection the frame was queued for, skipping it if that
	/// connection has closed since. The lock is held only to take a duplicate of the
	/// descriptor, never across the write, so `close()` never waits on a slow Discord; its
	/// shutdown ends a blocked write at once. A failed write shuts the socket down, so the
	/// reader ends the connection.
	private func write(_ bytes: Data, connection: Int) {
		lock.lock()
		let handle = descriptor >= 0 && connectionID == connection ? dup(descriptor) : -1
		lock.unlock()
		guard handle >= 0 else {
			return
		}
		defer { Darwin.close(handle) }
		var offset = 0
		while offset < bytes.count {
			let written = bytes.withUnsafeBytes { buffer -> Int in
				guard let base = buffer.baseAddress else {
					return -1
				}
				return Darwin.write(handle, base + offset, bytes.count - offset)
			}
			if written < 0 && errno == EINTR {
				continue
			}
			guard written > 0 else {
				shutdown(handle, SHUT_RDWR)
				return
			}
			offset += written
		}
	}

	/// Ends the connection. No `onDisconnect` follows a close asked for here.
	func close() {
		generation += 1
		isOpen = false
		lock.lock()
		connectionID += 1
		if descriptor >= 0 {
			shutdown(descriptor, SHUT_RDWR)
			descriptor = -1
		}
		lock.unlock()
	}

	private static func connect(to path: String) -> Int32? {
		var address = sockaddr_un()
		let pathBytes = Array(path.utf8)
		guard pathBytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
			return nil
		}
		let handle = socket(AF_UNIX, SOCK_STREAM, 0)
		guard handle >= 0 else {
			return nil
		}
		var on: Int32 = 1
		setsockopt(handle, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
		var sendTimeout = timeval(tv_sec: 1, tv_usec: 0)
		setsockopt(handle, SOL_SOCKET, SO_SNDTIMEO, &sendTimeout, socklen_t(MemoryLayout<timeval>.size))
		address.sun_family = sa_family_t(AF_UNIX)
		address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
		withUnsafeMutableBytes(of: &address.sun_path) { buffer in
			for (index, byte) in pathBytes.enumerated() {
				buffer[index] = byte
			}
			buffer[pathBytes.count] = 0
		}
		let result = withUnsafePointer(to: &address) { pointer in
			pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				Darwin.connect(handle, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
			}
		}
		guard result == 0 else {
			Darwin.close(handle)
			return nil
		}
		return handle
	}

	/// Reads frames until the socket ends or sends something invalid, then closes it.
	private func startReading(_ handle: Int32, generation: Int) {
		readQueue.async { [weak self] in
			var buffer = Data()
			var chunk = [UInt8](repeating: 0, count: 4096)
			reading: while true {
				let count = read(handle, &chunk, chunk.count)
				if count < 0 && errno == EINTR {
					continue
				}
				guard count > 0 else {
					break
				}
				buffer.append(chunk, count: count)
				while true {
					switch DiscordIPCFrame.decode(buffer) {
					case .needMore:
						continue reading
					case .invalid:
						break reading
					case let .frame(frame, consumed):
						buffer.removeFirst(consumed)
						DispatchQueue.main.async {
							guard let self, self.generation == generation else {
								return
							}
							self.onFrame?(frame)
						}
					}
				}
			}
			buffer.resetBytes(in: 0..<buffer.count)
			chunk.resetBytes(in: 0..<chunk.count)
			self?.release(handle)
			Darwin.close(handle)
			DispatchQueue.main.async {
				guard let self, self.generation == generation else {
					return
				}
				self.isOpen = false
				self.onDisconnect?()
			}
		}
	}

	/// Forgets `handle` before the reader closes it, so `send` never writes to a reused number.
	private func release(_ handle: Int32) {
		lock.lock()
		if descriptor == handle {
			descriptor = -1
		}
		lock.unlock()
	}

}
