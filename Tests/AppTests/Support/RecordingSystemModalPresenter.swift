//
//  RecordingSystemModalPresenter.swift
//  AppTests
//
//  Stands in for the system-modal Touch Bar calls, so a test can build, present and
//  dismiss the row without anything reaching the real Touch Bar.
//

import XCTest
@testable import TouchbarCustomizations

final class RecordingSystemModalPresenter: SystemModalPresenting {
	private(set) var presented = 0
	private(set) var dismissed = 0
	private(set) var minimized = 0
	private(set) var presentationModeWrites: [PresentationMode] = []
	/// Stands in for the agent's PresentationModeGlobal; each write updates it.
	var currentMode: PresentationMode = .appWithControlStrip
	var currentPresentationMode: PresentationMode { currentMode }

	var totalCalls: Int { presented + dismissed + minimized + presentationModeWrites.count }

	func present(_ touchBar: NSTouchBar?, placement: Int64, systemTrayItemIdentifier: NSTouchBarItem.Identifier?) { presented += 1 }
	func dismiss(_ touchBar: NSTouchBar?) { dismissed += 1 }
	func minimize(_ touchBar: NSTouchBar?) { minimized += 1 }
	func setPresentationMode(to mode: PresentationMode) -> Bool {
		presentationModeWrites.append(mode)
		currentMode = mode
		return true
	}
}

extension XCTestCase {
	/// Installs a recording presenter and in-memory defaults; both are restored after the test.
	@discardableResult
	func installRecordingPresenter() -> RecordingSystemModalPresenter {
		_ = makeIsolatedDefaults(for: self)
		let presenter = RecordingSystemModalPresenter()
		let previous = PrivateAPI.presenter
		PrivateAPI.presenter = presenter
		AppController.shared.resetUserHidden()
		addTeardownBlock {
			AppController.shared.tearDownTouchBar()
			AppController.shared.resetUserHidden()
			PrivateAPI.presenter = previous
		}
		return presenter
	}
}
