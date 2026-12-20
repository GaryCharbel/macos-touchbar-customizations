//
//  DiscordVoiceState.swift
//  Touchbar Customizations
//
//  Discord's mute and deafen state, read from the labels of the buttons Discord
//  itself puts on the Touch Bar. Labels match in English, exactly.
//

import Foundation

/// The two buttons the widget reads and may press, each with exactly its two labels.
enum DiscordButtonKind: CaseIterable {
	case mute, deafen

	/// The label shown while off (offers to turn on) and while on.
	var labels: Set<String> {
		switch self {
		case .mute:
			return ["Mute", "Unmute"]
		case .deafen:
			return ["Deafen", "Undeafen"]
		}
	}
}

struct DiscordVoiceState: Equatable {

	enum Mic { case live, muted, unknown }
	enum Sound { case on, deafened, unknown }

	var inCall: Bool
	var mic: Mic
	var sound: Sound

	static let notInCall = DiscordVoiceState(inCall: false, mic: .unknown, sound: .unknown)
	/// In a call (as far as anyone can tell) with nothing readable: dim, inert buttons.
	static let unknown = DiscordVoiceState(inCall: true, mic: .unknown, sound: .unknown)

	/// `Disconnect` means in a call. `Mute` means the mic is live (the button offers to
	/// mute), `Unmute` muted; `Deafen` means sound on, `Undeafen` deafened. Anything else,
	/// or two labels for one button, is unknown. During a call, a row whose labels are all
	/// blank (Discord coming to the front) is unknown, not "not in a call".
	static func parse(labels: [String], wasInCall: Bool = false) -> DiscordVoiceState {
		guard labels.contains("Disconnect") else {
			let allBlank = !labels.isEmpty
				&& labels.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
			return allBlank && wasInCall ? .unknown : .notInCall
		}
		let mic: Mic
		switch only(.mute, in: labels) {
		case "Mute": mic = .live
		case "Unmute": mic = .muted
		default: mic = .unknown
		}
		let sound: Sound
		switch only(.deafen, in: labels) {
		case "Deafen": sound = .on
		case "Undeafen": sound = .deafened
		default: sound = .unknown
		}
		return DiscordVoiceState(inCall: true, mic: mic, sound: sound)
	}

	/// The one label of `kind` in `labels`, or nil when there is none or more than one.
	private static func only(_ kind: DiscordButtonKind, in labels: [String]) -> String? {
		let hits = labels.filter { kind.labels.contains($0) }
		return hits.count == 1 ? hits[0] : nil
	}

}
