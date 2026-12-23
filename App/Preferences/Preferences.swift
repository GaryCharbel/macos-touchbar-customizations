//
//  Preferences.swift
//  Pock
//
//  Created by Pierluigi Galdi on 02/05/21.
//

import Foundation

extension NSNotification.Name {
	static let shouldReloadRow = NSNotification.Name("shouldReloadRow")
}

internal enum LayoutStyle: String {
	case fullWidth, withControlStrip
	var presentationMode: PresentationMode {
		switch self {
		case .withControlStrip:
			return .appWithControlStrip
		case .fullWidth:
			return .app
		}
	}
	var title: String {
		switch self {
		case .withControlStrip:
			return "layout-style.show-control-strip".localized
		case .fullWidth:
			return "layout-style.full-width".localized
		}
	}
}

/// Where `Preferences` reads and writes. `UserDefaults` in the app; tests use an in-memory store.
internal protocol PreferencesStoring: AnyObject {
	func object(forKey defaultName: String) -> Any?
	func set(_ value: Any?, forKey defaultName: String)
	func removeObject(forKey defaultName: String)
}

extension UserDefaults: PreferencesStoring {}

internal struct Preferences {
	/// Where every read and write goes. Tests swap in an in-memory store.
	static var store: PreferencesStoring = UserDefaults.standard
	/// The Launch at Login service. Tests swap in a fake so the real login item is never touched.
	static var loginItem: LoginItem = MainAppLoginItem()

	internal enum Keys: String {
		case allowBlankTouchBar
		case launchAtLogin
		case layoutStyle
		case mouseSupportEnabled
		case showTrackingArea
		case userDefinedPresentationMode
		/// The system Touch Bar mode the row replaced, kept until it is put back (#15).
		case presentationModeToRestore
        case showDebugConsoleOnLaunch
		case disabledWidgets
		case launcherApps
		/// Now Playing shows Spotify's album cover (network exception 1 of 3). Off by default.
		case spotifyCoversEnabled
		/// Now Playing looks up synced lyrics on lrclib.net (network exception 3 of 3). Off by default.
		case nowPlayingLyricsEnabled
		/// Discord voice status (network exception 2 of 3). Off by default.
		case discordVoiceStatusEnabled
		/// Gary's own Discord application's client id (public, not a secret). None by default.
		case discordClientID
		/// The redirect URI registered with that application. None by default.
		case discordRedirectURI
	}
	/// Registers or unregisters the login item. Returns false when the service refused: the
	/// status stays as it was, and the failure is logged.
	@discardableResult
	static func setLaunchAtLogin(_ on: Bool) -> Bool {
		do {
			try loginItem.setEnabled(on)
			return true
		} catch {
			Roger.debug("[Preferences] Launch at Login failed: \(error.localizedDescription)")
			return false
		}
	}

	static subscript<T>(_ key: Keys) -> T {
        get {
            // swiftlint:disable force_cast
            if key == .launchAtLogin {
                return (loginItem.status != .disabled) as! T
            }
            guard let value = store.object(forKey: key.rawValue) as? T else {
                // An unknown stored string falls through to the default below.
                if T.self == LayoutStyle.self, let raw = store.object(forKey: key.rawValue) as? String,
                   let style = LayoutStyle(rawValue: raw) {
                    return style as! T
                }
                if T.self == PresentationMode.self, let raw = store.object(forKey: key.rawValue) as? String,
                   let mode = PresentationMode(rawValue: raw) {
                    return mode as! T
                }
                switch key {
                case .allowBlankTouchBar, .launchAtLogin:
                    return false as! T
                case .layoutStyle:
                    return LayoutStyle.fullWidth as! T
                case .mouseSupportEnabled:
                    return true as! T
                case .showTrackingArea:
                    return false as! T
                case .userDefinedPresentationMode, .presentationModeToRestore:
                    return PresentationMode.undefined as! T
                case .showDebugConsoleOnLaunch, .spotifyCoversEnabled, .nowPlayingLyricsEnabled, .discordVoiceStatusEnabled:
                    return false as! T
                case .discordClientID, .discordRedirectURI:
                    return "" as! T
                case .disabledWidgets, .launcherApps:
                    return [String]() as! T
                }
            }
            return value
            // swiftlint:enable force_cast
        }
		set {
			if key == .launchAtLogin {
				if let boolValue = newValue as? Bool {
					setLaunchAtLogin(boolValue)
				}
			} else {
				store.set(newValue, forKey: key.rawValue)
			}
		}
	}
}
