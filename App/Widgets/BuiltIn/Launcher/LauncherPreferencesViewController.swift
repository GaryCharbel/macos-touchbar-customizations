//
//  LauncherPreferencesViewController.swift
//  Touchbar Customizations
//
//  The Launcher's preferences pane: add, order and remove the apps on the row.
//  Every change goes through `LauncherStore`, so the Touch Bar reloads.
//

import AppKit
import PockKit

final class LauncherPreferencesViewController: NSViewController, PKWidgetPreference {

	static let rowPasteboardType = NSPasteboard.PasteboardType("com.garycharbel.touchbar-customizations.launcher-row")

	static var nibName: NSNib.Name {
		return "LauncherPreferences"
	}

	/// The list being edited. Set before the view loads to inject another one.
	var store = LauncherStore()

	private let tableView = NSTableView()
	private var apps: [LauncherApp] = []
	private var observer: NSObjectProtocol?

	private static let columnIdentifier = NSUserInterfaceItemIdentifier("app")

	deinit {
		if let observer = observer {
			NotificationCenter.default.removeObserver(observer)
		}
	}

	// MARK: View

	override func loadView() {
		let addButton = NSButton(title: "+ ADD", target: self, action: #selector(addClicked))
		let removeButton = NSButton(title: "- REMOVE", target: self, action: #selector(removeClicked))
		[addButton, removeButton].forEach {
			LookStyle.textButton($0)
			$0.translatesAutoresizingMaskIntoConstraints = false
		}
		addButton.setAccessibilityLabel("Add apps")
		removeButton.setAccessibilityLabel("Remove selected apps")

		let column = NSTableColumn(identifier: Self.columnIdentifier)
		column.resizingMask = .autoresizingMask
		tableView.addTableColumn(column)
		tableView.headerView = nil
		tableView.rowHeight = 24
		tableView.backgroundColor = .clear
		tableView.selectionHighlightStyle = .none
		tableView.allowsMultipleSelection = true
		tableView.gridStyleMask = []
		tableView.intercellSpacing = .zero
		tableView.dataSource = self
		tableView.delegate = self
		tableView.registerForDraggedTypes([Self.rowPasteboardType])
		tableView.setDraggingSourceOperationMask(.move, forLocal: true)
		tableView.setAccessibilityLabel("Launcher apps")

		let scroll = NSScrollView()
		scroll.documentView = tableView
		scroll.drawsBackground = false
		scroll.borderType = .noBorder
		scroll.hasVerticalScroller = true
		scroll.translatesAutoresizingMaskIntoConstraints = false

		let root = NSView()
		root.addSubview(scroll)
		root.addSubview(addButton)
		root.addSubview(removeButton)
		NSLayoutConstraint.activate([
			root.widthAnchor.constraint(greaterThanOrEqualToConstant: 360),
			root.heightAnchor.constraint(greaterThanOrEqualToConstant: 240),
			scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
			scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
			scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
			scroll.bottomAnchor.constraint(equalTo: addButton.topAnchor, constant: -8),
			addButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
			addButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8),
			removeButton.leadingAnchor.constraint(equalTo: addButton.trailingAnchor, constant: 16),
			removeButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8)
		])
		view = root
		reload()
		observer = NotificationCenter.default.addObserver(forName: .launcherAppsDidChange, object: nil, queue: .main) { [weak self] _ in
			self?.reload()
		}
	}

	private func reload() {
		apps = store.apps()
		tableView.reloadData()
	}

	// MARK: Model

	var numberOfRows: Int {
		return apps.count
	}

	/// `MISSING` when the app at `row` isn't installed; `nil` otherwise.
	func statusText(at row: Int) -> String? {
		guard apps.indices.contains(row) else {
			return nil
		}
		return apps[row].url == nil ? "MISSING" : nil
	}

	/// Adds the `.app` bundles among `urls`, in order. Anything else is ignored.
	func add(urls: [URL]) {
		for url in urls where url.pathExtension.lowercased() == "app" {
			guard let identifier = Bundle(url: url)?.bundleIdentifier else {
				continue
			}
			store.add(identifier)
		}
		reload()
	}

	/// Moves the row at `from` to the table's insertion index (0...count).
	func moveRow(from: Int, toInsertionIndex row: Int) {
		let to = row > from ? row - 1 : row
		store.move(from: from, to: to)
		reload()
	}

	func reset() {
		for identifier in store.bundleIdentifiers {
			store.remove(identifier)
		}
		reload()
	}

	// MARK: Actions

	@objc private func addClicked() {
		let panel = NSOpenPanel()
		panel.allowedContentTypes = [.applicationBundle]
		panel.allowsMultipleSelection = true
		panel.canChooseDirectories = false
		panel.directoryURL = URL(fileURLWithPath: "/Applications")
		guard panel.runModal() == .OK else {
			return
		}
		add(urls: panel.urls)
	}

	@objc private func removeClicked() {
		let identifiers = tableView.selectedRowIndexes.compactMap { apps.indices.contains($0) ? apps[$0].bundleIdentifier : nil }
		identifiers.forEach { store.remove($0) }
		reload()
	}

}

// MARK: Table

extension LauncherPreferencesViewController: NSTableViewDataSource, NSTableViewDelegate {

	func numberOfRows(in tableView: NSTableView) -> Int {
		return apps.count
	}

	func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
		guard apps.indices.contains(row) else {
			return nil
		}
		let app = apps[row]
		let icon = NSImageView()
		if let url = app.url {
			// Cropped to the artwork, as on the Touch Bar.
			icon.image = LauncherIconCache.shared.icon(forPath: url.path, side: 16) { [store] in
				store.locator.icon(forFile: url.path)
			}
		}
		icon.imageScaling = .scaleProportionallyUpOrDown
		icon.setAccessibilityElement(false)
		// The selected row: the ▸ marker and near-white text, not colour alone.
		let selected = tableView.selectedRowIndexes.contains(row)
		let marker = SelectionMarkerView()
		marker.isHidden = !selected
		let name = NSTextField(labelWithString: app.name.uppercased())
		LookStyle.body(name)
		name.textColor = selected ? Palette.nearWhite.nsColor : Palette.lavender.nsColor
		name.lineBreakMode = .byTruncatingTail
		let status = NSTextField(labelWithString: statusText(at: row) ?? "")
		LookStyle.body(status)
		let cell = NSView()
		[marker, icon, name, status].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			cell.addSubview($0)
		}
		NSLayoutConstraint.activate([
			marker.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
			marker.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			marker.widthAnchor.constraint(equalToConstant: marker.intrinsicContentSize.width),
			marker.heightAnchor.constraint(equalToConstant: marker.intrinsicContentSize.height),
			icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 16),
			icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			icon.widthAnchor.constraint(equalToConstant: 16),
			icon.heightAnchor.constraint(equalToConstant: 16),
			name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
			name.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			status.leadingAnchor.constraint(greaterThanOrEqualTo: name.trailingAnchor, constant: 8),
			status.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
			status.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
		])
		name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		// One VoiceOver element per row, read as a row of the list.
		cell.setAccessibilityElement(true)
		cell.setAccessibilityRole(.row)
		cell.setAccessibilitySelected(selected)
		cell.setAccessibilityLabel(statusText(at: row).map { "\(app.name), \($0.lowercased())" } ?? app.name)
		return cell
	}

	func tableViewSelectionDidChange(_ notification: Notification) {
		tableView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<apps.count), columnIndexes: IndexSet(integer: 0))
	}

	func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
		let item = NSPasteboardItem()
		item.setString(String(row), forType: Self.rowPasteboardType)
		return item
	}

	func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
		guard info.draggingSource as? NSTableView === tableView else {
			return []
		}
		tableView.setDropRow(row, dropOperation: .above)
		return .move
	}

	func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
		guard let text = info.draggingPasteboard.pasteboardItems?.first?.string(forType: Self.rowPasteboardType),
			  let from = Int(text), apps.indices.contains(from) else {
			return false
		}
		moveRow(from: from, toInsertionIndex: row)
		return true
	}

}
