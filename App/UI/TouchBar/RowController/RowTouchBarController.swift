//
//  RowTouchBarController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 10/03/21.
//

import Foundation
import PockKit

/// Customization identifier
extension NSTouchBar.CustomizationIdentifier {
	static let row = "PockTouchBarController"
}

extension NSNotification.Name {
	/// Posted after Customize Touch Bar closes: the items on the row may have changed.
	static let rowItemsDidChange = NSNotification.Name("rowItemsDidChange")
}

/// The row: the main Touch Bar controller
internal class RowTouchBarController: PKTouchBarMouseController {

	/// Data
	private(set) var widgets: [NSTouchBarItem.Identifier: PKWidgetInfo] = [:]
	private(set) var cachedItems: [NSTouchBarItem.Identifier: NSTouchBarItem] = [:]
	
	private var currentItems: [NSTouchBarItem.Identifier] {
		return touchBar?.itemIdentifiers ?? []
	}
	private var emptyTouchBarController: EmptyTouchBarController?
	/// The layout the row was last presented with (`nil` before the first present).
	private(set) var presentedLayout: LayoutStyle?
	
	internal var allowedCustomizationIdentifiers: [NSTouchBarItem.Identifier] {
		return BuiltInWidgets.all.map { NSTouchBarItem.Identifier($0.bundleIdentifier) } + [.flexibleSpace]
	}
	
	// MARK: Mouse Support
	private var touchBarView: NSView? {
		guard let view = PrivateAPI.topLevelTouchBarView else {
            Roger.debug("Touch Bar is not available.")
            return nil
		}
		return view
	}
	public override var parentView: NSView? {
		get {
			return touchBarView
		} set {
			super.parentView = newValue
		}
	}
	
	// MARK: Overrides
	override func didLoad() {
		super.didLoad()
		Roger.debug("[RowTouchBarController] Loaded.")
	}
	
	deinit {
		Roger.info("Deinit")
		flushWidgetItems()
		emptyTouchBarController = nil
		touchBar = nil
	}

	override func present() {
        guard AppController.shared.isLocked == false, isVisible == false else {
			return
		}
		loadWidgets()
		let placement: Int64
		let presentationMode: PresentationMode
		let layout: LayoutStyle = Preferences[.layoutStyle]
		presentedLayout = layout
		switch layout {
		case .withControlStrip:
			placement = 0
			presentationMode = .appWithControlStrip
		case .fullWidth:
			placement = 1
			presentationMode = .app
		}
		isVisible = true
		PrivateAPI.presentSystemModal(touchBar, placement: placement, systemTrayItemIdentifier: nil)
		PresentationModeRecovery.willChange(from: PrivateAPI.presenter.currentPresentationMode, to: presentationMode)
		TouchBarHelper.setPresentationMode(to: presentationMode)
		checkForBlankTouchBar()
		// The customization flow presents and minimizes the row without going through AppController,
		// so the activity refresh and its delayed retries start here.
		AppController.shared.rowDidPresent()
	}
	
	override func minimize() {
		emptyTouchBarController?.dismiss()
		super.minimize()
		AppController.shared.refreshRowActivity()
	}
	
	override func dismiss() {
		emptyTouchBarController?.dismiss()
		guard isVisible else {
			return
		}
		PresentationModeRecovery.restore()
		super.dismiss()
	}
	
	private var disabledIdentifiers: Set<String> {
		return Set(Preferences[.disabledWidgets] as [String])
	}

	/// True when no enabled widget is on the row. Disabled placeholders and flexible
	/// spaces do not count.
	var rowIsBlank: Bool {
		let disabled = disabledIdentifiers
		return !currentItems.contains { widgets[$0] != nil && !disabled.contains($0.rawValue) }
	}

	private func loadWidgets() {
		widgets.removeAll()
		for widget in WidgetsLoader.installedWidgets where widget.loaded {
			widgets[NSTouchBarItem.Identifier(widget.bundleIdentifier)] = widget
		}
	}

	private func flushWidgetItems() {
		cachedItems.removeAll()
		widgets.removeAll()
	}

	/// Setup Touch Bar
	override func makeTouchBar() -> NSTouchBar? {
		loadWidgets()
		let touchBar = NSTouchBar()
		touchBar.delegate = self
		touchBar.defaultItemIdentifiers = BuiltInWidgets.defaultRow
		touchBar.customizationIdentifier = .row
		touchBar.customizationAllowedItemIdentifiers = allowedCustomizationIdentifiers
		for key in widgets.keys {
			Roger.info("[\(key.rawValue)] - Allowed for customization")
		}
		return touchBar
	}

	/// Make Touch Bar item for given identifier
	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		guard let widget = widgets[identifier] else {
			Roger.error("Can't find `NSTouchBarItem` for given identifier: `\(identifier)`")
			return nil
		}
		let isDisabled = disabledIdentifiers.contains(widget.bundleIdentifier)
		if let item = cachedItems[identifier], (item is DisabledWidgetTouchBarItem) == isDisabled {
			Roger.info("[\(identifier.rawValue)][item] - cached")
			return item
		}
		Roger.info("[\(identifier.rawValue)][item] - initializes")
		let item: NSTouchBarItem?
		if isDisabled {
			item = DisabledWidgetTouchBarItem(identifier: identifier, name: widget.name)
		} else {
			item = PKWidgetTouchBarItem(widget: widget)
		}
		cachedItems[identifier] = item
		return item
	}
	
	// MARK: Blank Touch Bar
	private func checkForBlankTouchBar() {
		emptyTouchBarController?.dismiss()
		emptyTouchBarController = nil
		guard Preferences[.allowBlankTouchBar] == false else {
			return
		}
		async(after: 0.225) { [weak self] in
			guard let self = self else {
				return
			}
			if self.rowIsBlank {
				self.emptyTouchBarController = AppController.shared.showEmptyTouchBarController(with: .empty)
			}
		}
	}
	
	// MARK: Mouse delegates
	
	private var mouseDelegates: [PKScreenEdgeMouseDelegate] {
		return cachedItems.values.compactMap({ ($0 as? PKWidgetTouchBarItem)?.widget as? PKScreenEdgeMouseDelegate })
	}
	
	// MARK: Mouse Overrides
	override func reloadScreenEdgeController() {
		self.edgeController?.tearDown(invalidate: true)
		self.edgeController = nil
		if Preferences[.mouseSupportEnabled], let parentView = parentView {
			let color: NSColor = Preferences[.showTrackingArea] ? .systemBlue : .clear
			self.edgeController = PKScreenEdgeController(mouseDelegate: self, parentView: parentView, barColor: color)
		}
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, mouseEnteredAtLocation location: NSPoint, in view: NSView) {
		super.screenEdgeController(controller, mouseEnteredAtLocation: location, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController(controller, mouseEnteredAtLocation: location, in: view)
		})
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, mouseMovedAtLocation location: NSPoint, in view: NSView) {
		super.screenEdgeController(controller, mouseMovedAtLocation: location, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController(controller, mouseMovedAtLocation: location, in: view)
		})
	}
    
    private func screenEdgeController(_ controller: PKScreenEdgeController, mouseScrollWithDelta delta: CGFloat, atLocation location: NSPoint, in view: NSView, event: NSEvent) {
        mouseDelegates.forEach({
            $0.screenEdgeController?(controller, mouseScrollWithDelta: delta, atLocation: location, in: view)
        })
    }
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, mouseClickAtLocation location: NSPoint, in view: NSView) {
		super.screenEdgeController(controller, mouseClickAtLocation: location, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController(controller, mouseClickAtLocation: location, in: view)
		})
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, mouseExitedAtLocation location: NSPoint, in view: NSView) {
		super.screenEdgeController(controller, mouseExitedAtLocation: location, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController(controller, mouseExitedAtLocation: location, in: view)
		})
	}
	
	// MARK: Dragging Overrides
	/// The dragged-file label in the pixel look.
	override func makeDraggingInfoView(filepath: URL) -> PKDraggingInfoView {
		return Self.makeLookDraggingInfoView(filepath: filepath)
	}

	override func screenEdgeController(_ controller: PKScreenEdgeController, draggingEntered info: NSDraggingInfo, filepath: String, in view: NSView) -> NSDragOperation {
		var returnable: NSDragOperation?
		for delegate in mouseDelegates {
			guard let operation = delegate.screenEdgeController?(controller, draggingEntered: info, filepath: filepath, in: view) else {
				continue
			}
			returnable = operation
			self.showDraggingInfo(info, filepath: filepath)
			break
		}
		return returnable ?? super.screenEdgeController(controller, draggingEntered: info, filepath: filepath, in: view)
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, draggingUpdated info: NSDraggingInfo, filepath: String, in view: NSView) -> NSDragOperation {
		var returnable: NSDragOperation?
		for delegate in mouseDelegates {
			guard let operation = delegate.screenEdgeController?(controller, draggingUpdated: info, filepath: filepath, in: view) else {
				continue
			}
			returnable = operation
			self.updateCursorLocation(info.draggingLocation)
			self.updateDraggingInfoLocation(info.draggingLocation)
			break
		}
		return returnable ?? super.screenEdgeController(controller, draggingUpdated: info, filepath: filepath, in: view)
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, performDragOperation info: NSDraggingInfo, filepath: String, in view: NSView) -> Bool {
		var returnable: Bool?
		for delegate in mouseDelegates {
			guard let operation = delegate.screenEdgeController?(controller, performDragOperation: info, filepath: filepath, in: view) else {
				continue
			}
			returnable = operation
			break
		}
		return returnable ?? super.screenEdgeController(controller, performDragOperation: info, filepath: filepath, in: view)
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, draggingEnded info: NSDraggingInfo, in view: NSView) {
		super.screenEdgeController(controller, draggingEnded: info, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController?(controller, draggingEnded: info, in: view)
		})
	}

}
