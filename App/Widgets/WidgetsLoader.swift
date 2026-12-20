//
//  WidgetsLoader.swift
//  Pock
//
//  Created by Pierluigi Galdi on 10/03/21.
//

import Foundation
import PockKit

// MARK: Notifications

extension NSNotification.Name {
	static let didLoadWidgets = NSNotification.Name("didLoadWidgets")
}

// MARK: Loader

internal final class WidgetsLoader {

	/// Typealias
	typealias WidgetsLoaderHandler = ([PKWidgetInfo]) -> Void

	/// Widgets to put on the row: the built-in list minus the disabled ones
	public static var loadedWidgets: [PKWidgetInfo] {
		let disabled: [String] = Preferences[.disabledWidgets]
		return installedWidgets.filter { $0.loaded && !disabled.contains($0.bundleIdentifier) }
	}

	/// List of built-in widgets (enabled or not)
	public static var installedWidgets: [PKWidgetInfo] {
		return BuiltInWidgets.all
	}

	/// Publish the built-in widgets
	internal func loadInstalledWidgets(_ completion: @escaping WidgetsLoaderHandler) {
		completion(WidgetsLoader.installedWidgets)
		NotificationCenter.default.post(name: .didLoadWidgets, object: nil)
	}

}
