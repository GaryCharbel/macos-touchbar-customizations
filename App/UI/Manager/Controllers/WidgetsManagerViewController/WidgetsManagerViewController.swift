//
//  WidgetsManagerViewController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 30/04/21.
//
//  Touchbar Customizations: built in code in the pixel look. Left, the widgets in registry
//  order with their on/off switches and CUSTOMIZE ROW…; right, the selected widget's name,
//  author, version and preferences pane. No boxes or separators.
//

import Cocoa
import PockKit
import TinyConstraints

/// Lets a click on a row's switch reach the switch instead of only selecting the row.
private final class WidgetListTableView: NSTableView {
	override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
		if responder is PixelSwitch {
			return true
		}
		return super.validateProposedFirstResponder(responder, for: event)
	}
}

class WidgetsManagerViewController: NSViewController {

	enum Layout {
		static let width: CGFloat = 840
		static let height: CGFloat = 500
		static let titleBar: CGFloat = 28
		static let listWidth: CGFloat = 300
		static let detailX: CGFloat = 330
	}

	// MARK: Cell Identifiers

	private enum CellIdentifiers {
		static let widgetCell: NSUserInterfaceItemIdentifier = NSUserInterfaceItemIdentifier("widgetCellIdentifier")
	}

	// MARK: UI Elements
	///
	/// Common UI elements
	let titleLabel = NSTextField(labelWithString: "")
	private(set) var tableView: NSTableView!
	let customizeRowButton = NSButton(title: "", target: nil, action: nil)
	/// Selected widget's UI elements
	let widgetNameLabel = NSTextField(labelWithString: "")
	let widgetAuthorLabel = NSTextField(labelWithString: "")
	let widgetVersionLabel = NSTextField(labelWithString: "")
	let widgetPreferencesContainer = NSView()
	let widgetPreferencesStatusLabel = NSTextField(wrappingLabelWithString: "")
	let widgetPreferencesResetButton = NSButton(title: "", target: nil, action: nil)

	// MARK: Data

	/// Where the list comes from; its order is kept as given (never sorted). Tests swap it.
	var widgetSource: () -> [PKWidgetInfo] = { WidgetsLoader.installedWidgets }

	/// The built-in widgets, in registry order.
	private var widgets: [PKWidgetInfo] {
		return widgetSource()
	}

	/// True while the selected widget's preferences pane is in the container.
	var showsPreferencesPane: Bool {
		return selectedPreferences != nil
	}

	/// Identifiers in list order.
	var listedIdentifiers: [String] {
		return widgets.map(\.bundleIdentifier)
	}

	private var selectedWidget: PKWidgetInfo? {
		didSet {
			updateUIElementsForSelectedWidget()
			updatePreferencesContainerForSelectedPreferences()
		}
	}
	private var selectedPreferences: PKWidgetPreference?
	/// True while `reload()` rebuilds the list; selection changes then are not the user's.
	private var isReloadingList = false

	/// Bundle identifier of the widget to select when the window opens.
	internal var initialSelection: String?

	/// Set of disabled widget's `bundleIdentifier` to avoid user selection
	private var disabledWidgets: Set<String> {
		return Set(Preferences[.disabledWidgets] as [String])
	}

	// MARK: Overrides

	override var title: String? {
		get {
			return "widgets-manager.list.title".localized
		}
		set {
			view.window?.title = newValue ?? ""
		}
	}

	override func loadView() {
		let root = NSView(frame: NSRect(x: 0, y: 0, width: Layout.width, height: Layout.height))
		view = root
		buildContent(in: root)
	}

	override func viewDidLoad() {
		super.viewDidLoad()
		self.configureUIElements()
		self.tableView.reloadData()
		let initialRow = initialSelection.flatMap { identifier in
			widgets.firstIndex(where: { $0.bundleIdentifier == identifier })
		} ?? (widgets.isEmpty ? nil : 0)
		if let row = initialRow {
			self.tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
			self.tableView.scrollRowToVisible(row)
		}
		self.selectedWidget = initialRow.map { widgets[$0] }
		if !AppDelegate.isRunningTests, AppController.shared.isVisible == false {
			AppController.shared.reload(shouldReloadWidgets: false)
		}
		NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .didLoadWidgets, object: nil)
	}

	override func viewWillAppear() {
		super.viewWillAppear()
		NSApp.activate(ignoringOtherApps: true)
	}

	override func viewWillDisappear() {
		super.viewWillDisappear()
		NSApp.deactivate()
	}

	private func configureUIElements() {
		titleLabel.stringValue = "widgets-manager.list.title".localized.uppercased()
		titleLabel.font = PixelFont.regular.nsFont(size: 16)
		titleLabel.textColor = Palette.lavender.nsColor
		titleLabel.alignment = .center
		titleLabel.setAccessibilityElement(false)
		widgetNameLabel.font = PixelFont.bold.nsFont(size: 24)
		widgetNameLabel.textColor = Palette.nearWhite.nsColor
		widgetNameLabel.lineBreakMode = .byTruncatingTail
		LookStyle.small(widgetAuthorLabel)
		LookStyle.small(widgetVersionLabel)
		LookStyle.body(widgetPreferencesStatusLabel)
		widgetPreferencesStatusLabel.textColor = Palette.faceShade.nsColor
		widgetPreferencesStatusLabel.alignment = .center
		widgetPreferencesResetButton.title = "widgets-manager.list.reset-preferences".localized.uppercased()
		widgetPreferencesResetButton.target = self
		widgetPreferencesResetButton.action = #selector(resetWidgetPreferences(_:))
		LookStyle.textButton(widgetPreferencesResetButton)
		customizeRowButton.title = "preferences.widgets.customize-row".localized.uppercased()
		customizeRowButton.target = self
		customizeRowButton.action = #selector(openRowCustomization)
		LookStyle.textButton(customizeRowButton)
		customizeRowButton.setAccessibilityLabel("Customize row")
	}

	private func buildContent(in root: NSView) {
		let table = WidgetListTableView()
		let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("nameCellIdentifier"))
		column.resizingMask = .autoresizingMask
		table.addTableColumn(column)
		table.headerView = nil
		table.rowHeight = PKWidgetCellView.height
		table.intercellSpacing = .zero
		table.backgroundColor = .clear
		table.selectionHighlightStyle = .none
		table.gridStyleMask = []
		table.allowsEmptySelection = false
		table.allowsMultipleSelection = false
		table.dataSource = self
		table.delegate = self
		table.setAccessibilityLabel("widgets-manager.list.title".localized)
		tableView = table

		let scroll = NSScrollView()
		scroll.documentView = table
		scroll.drawsBackground = false
		scroll.borderType = .noBorder
		scroll.hasVerticalScroller = true
		scroll.autohidesScrollers = true

		let metaRow = NSStackView(views: [widgetAuthorLabel, widgetVersionLabel])
		metaRow.orientation = .horizontal
		metaRow.spacing = 48

		for view in [titleLabel, scroll, customizeRowButton, widgetNameLabel, metaRow,
					 widgetPreferencesContainer, widgetPreferencesResetButton] as [NSView] {
			view.translatesAutoresizingMaskIntoConstraints = false
			root.addSubview(view)
		}
		widgetPreferencesStatusLabel.translatesAutoresizingMaskIntoConstraints = false
		widgetPreferencesContainer.addSubview(widgetPreferencesStatusLabel)

		NSLayoutConstraint.activate([
			titleLabel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
			titleLabel.centerYAnchor.constraint(equalTo: root.topAnchor, constant: Layout.titleBar / 2),

			scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 48),
			scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
			scroll.widthAnchor.constraint(equalToConstant: Layout.listWidth),
			scroll.bottomAnchor.constraint(equalTo: customizeRowButton.topAnchor, constant: -24),
			customizeRowButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 40),
			customizeRowButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -24),

			widgetNameLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 44),
			widgetNameLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Layout.detailX),
			widgetNameLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -24),
			metaRow.topAnchor.constraint(equalTo: widgetNameLabel.bottomAnchor, constant: 12),
			metaRow.leadingAnchor.constraint(equalTo: widgetNameLabel.leadingAnchor),

			widgetPreferencesContainer.topAnchor.constraint(equalTo: metaRow.bottomAnchor, constant: 16),
			widgetPreferencesContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Layout.detailX - 8),
			widgetPreferencesContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
			widgetPreferencesContainer.bottomAnchor.constraint(equalTo: widgetPreferencesResetButton.topAnchor, constant: -16),
			widgetPreferencesResetButton.leadingAnchor.constraint(equalTo: widgetNameLabel.leadingAnchor),
			widgetPreferencesResetButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -24),

			widgetPreferencesStatusLabel.centerYAnchor.constraint(equalTo: widgetPreferencesContainer.centerYAnchor),
			widgetPreferencesStatusLabel.leadingAnchor.constraint(equalTo: widgetPreferencesContainer.leadingAnchor, constant: 20),
			widgetPreferencesStatusLabel.trailingAnchor.constraint(equalTo: widgetPreferencesContainer.trailingAnchor, constant: -20),
		])
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
		selectedWidget = nil
		Roger.debug("[WidgetsManager][List] - deinit")
	}

}

// MARK: Methods

extension WidgetsManagerViewController {

	@objc private func reload() {
		async { [weak self] in
			guard let self = self else { return }
			let selected = self.tableView.selectedRowIndexes
			// reloadData() may drop the selection and re-selecting may or may not send a
			// change; ignore both and refresh the selected widget below, once.
			self.isReloadingList = true
			self.tableView.reloadData()
			self.tableView.selectRowIndexes(selected, byExtendingSelection: false)
			self.isReloadingList = false
			// A widget turned off or on (or reset) changes what the detail pane shows.
			let row = self.tableView.selectedRow
			self.selectedWidget = self.widgets.indices.contains(row) ? self.widgets[row] : nil
			self.tableView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<self.widgets.count), columnIndexes: IndexSet(integer: 0))
		}
	}

	@objc private func openRowCustomization() {
		AppController.shared.openRowCustomizationPalette()
	}

	private func updateUIElementsForSelectedWidget() {
		guard let widget = selectedWidget else {
			widgetNameLabel.stringValue = "widgets-manager.list.select-widget".localized.uppercased()
			widgetAuthorLabel.stringValue = ""
			widgetVersionLabel.stringValue = ""
			return
		}
		widgetNameLabel.stringValue = widget.name.uppercased()
		widgetAuthorLabel.stringValue = "\("widgets-manager.author".localized.uppercased())  \(widget.author.uppercased())"
		widgetVersionLabel.stringValue = "\("widgets-manager.version".localized.uppercased())  \(widget.fullVersion)"
	}

	private func updatePreferencesContainerForSelectedPreferences() {
		guard let widget = selectedWidget, let clss = widget.preferencesClass as? PKWidgetPreference.Type else {
			unloadPreferencesContainerWithTitle("widgets-manager.list.no-preferences".localized)
			selectedPreferences = nil
			return
		}
		if disabledWidgets.contains(where: { $0 == widget.bundleIdentifier }) {
			unloadPreferencesContainerWithTitle(String(format: "widgets-manager.list.did-update".localized, widget.name))
		} else {
			unloadPreferencesContainerWithTitle("widgets-manager.loading-preferences".localized)
			selectedPreferences = clss.init(nibName: clss.nibName, bundle: Bundle(for: clss))
			loadPreferencesContainerForSelectedPreferences()
		}
	}

	private func loadPreferencesContainerForSelectedPreferences() {
		guard let preferences = selectedPreferences else {
			return
		}
		widgetPreferencesStatusLabel.stringValue = ""
		widgetPreferencesStatusLabel.isHidden = true
		addChild(preferences)
		widgetPreferencesContainer.addSubview(preferences.view)
		preferences.view.edgesToSuperview()
		widgetPreferencesResetButton.isHidden = !(preferences.hasResettableSettings ?? true)
	}

	private func unloadPreferencesContainerWithTitle(_ title: String) {
        widgetPreferencesResetButton.isHidden = true
        selectedPreferences?.view.removeFromSuperview()
		selectedPreferences?.removeFromParent()
		selectedPreferences = nil
		widgetPreferencesStatusLabel.stringValue = title.uppercased()
		widgetPreferencesStatusLabel.isHidden = false
	}

    @objc private func resetWidgetPreferences(_ sender: Any?) {
        selectedPreferences?.reset()
        unloadPreferencesContainerWithTitle("widgets-manager.list.resetting-preferences".localized)
        async(after: 1.325) { [weak self] in
            self?.updatePreferencesContainerForSelectedPreferences()
        }
    }

}

// MARK: Table - Data Source

extension WidgetsManagerViewController: NSTableViewDataSource {

	func numberOfRows(in tableView: NSTableView) -> Int {
		return widgets.count
	}

	func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
		return PKWidgetCellView.height
	}

}

// MARK: Table - Delegate

extension WidgetsManagerViewController: NSTableViewDelegate {

	/// View for cell in row
	func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
		guard row < widgets.count else {
			return nil
		}
		let cell: PKWidgetCellView
		if let reused = tableView.makeView(withIdentifier: CellIdentifiers.widgetCell, owner: nil) as? PKWidgetCellView {
			cell = reused
		} else {
			cell = PKWidgetCellView(selectable: true)
			cell.identifier = CellIdentifiers.widgetCell
		}
		cell.configure(with: widgets[row], selected: tableView.selectedRowIndexes.contains(row))
		return cell
	}

	func tableViewSelectionDidChange(_ notification: Notification) {
		guard !isReloadingList else { return }
		self.selectedWidget = tableView.selectedRow > -1 ? widgets[tableView.selectedRow] : nil
		// Move the ▸ marker and the bold name to the new row.
		tableView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<widgets.count), columnIndexes: IndexSet(integer: 0))
	}

}
