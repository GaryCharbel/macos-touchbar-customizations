//
//  PKWidgetInfo.swift
//  Pock
//
//  Created by Pierluigi Galdi on 30/04/21.
//

import AppKit
import PockKit

public struct PKWidgetInfo: Equatable {
	
	/// Compare if two widgets are equal based on their `bundleIdentifier`
	public static func == (lhs: PKWidgetInfo, rhs: PKWidgetInfo) -> Bool {
		return lhs.bundleIdentifier == rhs.bundleIdentifier
	}
	
	// MARK: Data
	let bundleIdentifier: String
	let principalClass: AnyClass?
	let name: String
	let author: String
	let version: String
	let loaded: Bool
	/// Which items the Touch Bar drops first when the row is too wide.
	let visibilityPriority: NSTouchBarItem.Priority
	
	var fullVersion: String {
		return version
	}
	
	// MARK: Preferences
	let preferencesClass: AnyClass?
	var hasPreferences: Bool {
		return preferencesClass != nil
	}
	
	// MARK: Built-in
	
	/// Describe a widget compiled into the app (no bundle; optionally with a preferences pane).
	public init(builtIn type: PKWidget.Type, identifier: String, name: String, version: String, preferences: PKWidgetPreference.Type? = nil, visibilityPriority: NSTouchBarItem.Priority = .normal) {
		self.bundleIdentifier = identifier
		self.principalClass = type
		self.name = name
		self.author = "Touchbar Customizations"
		self.version = version
		self.loaded = true
		self.preferencesClass = preferences as AnyClass?
		self.visibilityPriority = visibilityPriority
	}
	
}
