//
//  LoginItem.swift
//  Touchbar Customizations
//
//  Launch at Login, on the macOS login-item service.
//

import Foundation
import ServiceManagement

enum LoginItemStatus: Equatable {
	case enabled
	case disabled
	/// Registered, but the user still has to allow it in System Settings.
	case requiresApproval
}

protocol LoginItem {
	var status: LoginItemStatus { get }
	func setEnabled(_ on: Bool) throws
	func openSettings()
}

/// The app itself as a login item, through `SMAppService.mainApp`.
struct MainAppLoginItem: LoginItem {

	var status: LoginItemStatus {
		switch SMAppService.mainApp.status {
		case .enabled: return .enabled
		case .requiresApproval: return .requiresApproval
		default: return .disabled
		}
	}

	func setEnabled(_ on: Bool) throws {
		if on {
			if SMAppService.mainApp.status != .enabled {
				try SMAppService.mainApp.register()
			}
		} else if SMAppService.mainApp.status != .notRegistered {
			try SMAppService.mainApp.unregister()
		}
	}

	func openSettings() {
		SMAppService.openSystemSettingsLoginItems()
	}
}
