//
//  BuddySheet.swift
//  Touchbar Customizations
//
//  The buddy sprite sheet: the JSON written by Tools/Art/render-buddy.swift and
//  the atlas PNG next to it. Frames are cropped from the atlas once.
//

import AppKit
import ImageIO

/// `buddy-sheet-v3.json`. Keys the app does not use (palette, note, ...) are ignored.
struct BuddySheet: Decodable {

	struct Size: Decodable {
		let w: Int
		let h: Int
	}

	/// In atlas pixels, origin top-left.
	struct Rect: Decodable {
		let x: Int
		let y: Int
		let w: Int
		let h: Int
	}

	struct Frame: Decodable {
		let index: Int
		/// 0 means "hold": the frame stays until something else happens.
		let durationMs: Int
		let rect: Rect
	}

	struct ReduceMotion: Decodable {
		let mood: String
		let frame: Int
	}

	struct Mood: Decodable {
		let name: String
		let frames: [Frame]
		let loop: Bool
		let reduceMotion: ReduceMotion
		let restFrame: Int?
		let trigger: String?
	}

	static let resourceName = "buddy-sheet-v3"
	static let atlasName = "buddy-atlas-v3"

	let frameSize: Size
	let moods: [Mood]

	func mood(_ mood: BuddyMood) -> Mood? {
		return moods.first { $0.name == mood.rawValue }
	}

	static func load(from bundle: Bundle) throws -> BuddySheet {
		guard let url = bundle.url(forResource: resourceName, withExtension: "json") else {
			throw BuddyArtError.missingResource(resourceName + ".json")
		}
		// A local-file read by path (the network gate rejects URL-based reads).
		guard let data = FileManager.default.contents(atPath: url.path) else {
			throw BuddyArtError.missingResource(resourceName + ".json")
		}
		return try JSONDecoder().decode(BuddySheet.self, from: data)
	}

}

enum BuddyArtError: Error {
	case missingResource(String)
	case unreadableAtlas
	case frameOutsideAtlas(mood: String, index: Int)
}

/// The sheet plus every frame cropped into its own image, ready to show.
final class BuddyArt {

	/// Loaded once for every buddy; nil (and logged) if the bundle's art is missing or broken.
	static let shared: BuddyArt? = {
		do {
			return try BuddyArt.load(from: Bundle(for: BuddyArt.self))
		} catch {
			Roger.error("[Buddy] Can't load the sprite sheet: \(error)")
			return nil
		}
	}()

	let sheet: BuddySheet
	private let frames: [BuddyMood: [CGImage]]

	private init(sheet: BuddySheet, frames: [BuddyMood: [CGImage]]) {
		self.sheet = sheet
		self.frames = frames
	}

	func image(_ mood: BuddyMood, _ index: Int) -> CGImage? {
		guard let images = frames[mood], images.indices.contains(index) else {
			return nil
		}
		return images[index]
	}

	static func load(from bundle: Bundle) throws -> BuddyArt {
		let sheet = try BuddySheet.load(from: bundle)
		guard let url = bundle.url(forResource: BuddySheet.atlasName, withExtension: "png") else {
			throw BuddyArtError.missingResource(BuddySheet.atlasName + ".png")
		}
		guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
			  let atlas = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
			throw BuddyArtError.unreadableAtlas
		}
		let bounds = CGRect(x: 0, y: 0, width: atlas.width, height: atlas.height)
		var frames: [BuddyMood: [CGImage]] = [:]
		for mood in BuddyMood.allCases {
			guard let spec = sheet.mood(mood) else {
				continue
			}
			frames[mood] = try spec.frames.map { frame in
				let rect = CGRect(x: frame.rect.x, y: frame.rect.y, width: frame.rect.w, height: frame.rect.h)
				guard bounds.contains(rect), let image = atlas.cropping(to: rect) else {
					throw BuddyArtError.frameOutsideAtlas(mood: spec.name, index: frame.index)
				}
				return image
			}
		}
		return BuddyArt(sheet: sheet, frames: frames)
	}

}
