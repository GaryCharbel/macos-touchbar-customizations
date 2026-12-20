//
//  PreferencesViewController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 02/05/21.
//
//  Touchbar Customizations: built in code in the pixel look, in three tabs (GENERAL,
//  WIDGETS, CURSOR). Every option of the old single page is kept.
//

import Cocoa

class PreferencesViewController: NSViewController {

	enum Layout {
		static let width: CGFloat = 600
		static let height: CGFloat = 470
		/// The transparent title bar; the window title is drawn below it in Silkscreen.
		static let titleBar: CGFloat = 28
		static let margin: CGFloat = 32
		/// Cap top of the tab labels, below the title bar.
		static let tabsTop: CGFloat = titleBar + 12
		/// Space on each side of a tab label, so the strip never shifts.
		static let tabPadding: CGFloat = 24
		/// The underline's top is this far below the label's cap top (6 pt under the baseline).
		static let underlineGap: CGFloat = 16
		static let underlineHeight: CGFloat = 2
		/// Where the panes start, from the top of the window.
		static let panesTop: CGFloat = tabsTop + underlineGap + underlineHeight + 20
		static let indent: CGFloat = 24
		static let thumbnail = NSSize(width: 160, height: 22)
	}

	// MARK: UI Elements

	let titleLabel = NSTextField(labelWithString: "")

	/// Tabs
	private(set) var tabButtons: [PixelTabButton] = []
	let tabUnderline = PixelFillView(color: Palette.lavender)
	private(set) var panes: [NSView] = []
	private(set) var selectedTab = 0

	/// General
	let generalTitleLabel = NSTextField(labelWithString: "")
	let allowBlankTouchBarCheckbox = PixelCheckbox(title: "")
	let allowBlankTouchBarDescriptionLabel = NSTextField(wrappingLabelWithString: "")
	let launchAtLoginCheckbox = PixelCheckbox(title: "")
	/// Shown under the checkbox while macOS waits for the user to approve the login item.
	/// A button, so VoiceOver can press it; it opens the Login Items settings.
	let launchAtLoginNoteButton = NSButton(title: "", target: nil, action: nil)
	/// Shown under the checkbox when the login-item service refused a change.
	let launchAtLoginErrorLabel = NSTextField(labelWithString: "")

	/// Layout Styles
	let layoutStyleTitleLabel = NSTextField(labelWithString: "")
	let layoutStyleWithControlStripButton = NSButton()
	let layoutStyleWithControlStripLabel = NSTextField(labelWithString: "")
	let layoutStyleWithControlStripMarker = SelectionMarkerView()
	let layoutStyleFullWidthButton = NSButton()
	let layoutStyleFullWidthLabel = NSTextField(labelWithString: "")
	let layoutStyleFullWidthMarker = SelectionMarkerView()

	/// Double `^ control` shortcut
	let doubleControlTitleLabel = NSTextField(labelWithString: "")
	let doubleControlDescriptionLabel = NSTextField(wrappingLabelWithString: "")
	let defaultTouchBarPresentationModeLabel = NSTextField(labelWithString: "")
	let defaultTouchBarPresentationModePopUp: NSPopUpButton = PixelPopUpButton(frame: .zero, pullsDown: false)
	let defaultTouchBarPresentationModeDesc = NSTextField(wrappingLabelWithString: "")

	/// Widgets
	/// Where the WIDGETS tab's list comes from, in order (never sorted). Set before the view loads.
	var widgetSource: () -> [PKWidgetInfo] = { BuiltInWidgets.all }
	let widgetsTitleLabel = NSTextField(labelWithString: "")
	private(set) var widgetRows: [PKWidgetCellView] = []
	let customizeRowButton = NSButton(title: "", target: nil, action: nil)

	/// Cursor options
	let cursorOptionsTitleLabel = NSTextField(labelWithString: "")
	let enableMouseSupportCheckbox = PixelCheckbox(title: "")
	let showTrackingAreaCheckbox = PixelCheckbox(title: "")

	// MARK: Overrides

	override var title: String? {
		get {
			return "preferences.window.title".localized
		}
		set {
			view.window?.title = newValue ?? ""
		}
	}

	override func loadView() {
		let root = NSView(frame: NSRect(x: 0, y: 0, width: Layout.width, height: Layout.height))
		view = root
		localizeUIElements()
		buildTitle(in: root)
		buildTabs(in: root)
		panes = [makeGeneralPane(), makeWidgetsPane(), makeCursorPane()]
		let paneFrame = NSRect(x: 0, y: 0, width: Layout.width, height: Layout.height - Layout.panesTop)
		for pane in panes {
			pane.frame = paneFrame
			pane.autoresizingMask = [.width, .height]
			root.addSubview(pane)
		}
		selectTab(0)
	}

	override func viewDidLoad() {
		super.viewDidLoad()
		configureUIElements()
		if !AppDelegate.isRunningTests, AppController.shared.isVisible == false {
			AppController.shared.reload(shouldReloadWidgets: false)
		}
	}

	override func viewWillAppear() {
		super.viewWillAppear()
		NSApp.activate(ignoringOtherApps: true)
	}

	override func viewWillDisappear() {
		super.viewWillDisappear()
		NSApp.deactivate()
	}

	deinit {
		Roger.debug("[Preferences][ViewController] - deinit")
	}

	// MARK: Tabs

	/// Shows one tab's pane, moves the underline under its label and marks it selected.
	func selectTab(_ index: Int) {
		guard panes.indices.contains(index) else { return }
		selectedTab = index
		for (i, pane) in panes.enumerated() {
			pane.isHidden = i != index
		}
		for (i, tab) in tabButtons.enumerated() {
			tab.isActive = i == index
		}
		let tab = tabButtons[index]
		let width = CGFloat(PixelText.width(tab.title, font: .bold, pointsPerPixel: PixelTabButton.pointsPerPixel))
		tabUnderline.frame = NSRect(x: tab.frame.minX,
									y: tab.frame.maxY - Layout.underlineGap - Layout.underlineHeight,
									width: width, height: Layout.underlineHeight)
	}

	@objc private func didClickTab(_ sender: PixelTabButton) {
		guard let index = tabButtons.firstIndex(of: sender) else { return }
		selectTab(index)
	}

	private func buildTitle(in root: NSView) {
		titleLabel.stringValue = ("preferences.window.title".localized).uppercased()
		titleLabel.font = PixelFont.regular.nsFont(size: 16)
		titleLabel.textColor = Palette.lavender.nsColor
		titleLabel.alignment = .center
		titleLabel.setAccessibilityElement(false)
		titleLabel.sizeToFit()
		let height = titleLabel.frame.height
		titleLabel.frame = NSRect(x: 0, y: (Layout.height - Layout.titleBar / 2 - height / 2).rounded(),
								  width: Layout.width, height: height)
		titleLabel.autoresizingMask = [.width, .minYMargin]
		root.addSubview(titleLabel)
	}

	private func buildTabs(in root: NSView) {
		let titles = ["preferences.tabs.general", "preferences.tabs.widgets", "preferences.tabs.cursor"]
			.map { $0.localized.uppercased() }
		var slot = Layout.margin
		for title in titles {
			let tab = PixelTabButton(title: title, target: self, action: #selector(didClickTab(_:)))
			let x = slot + Layout.tabPadding
			tab.setFrameOrigin(NSPoint(x: x, y: Layout.height - Layout.tabsTop - tab.frame.height))
			tab.autoresizingMask = [.minYMargin]
			root.addSubview(tab)
			tabButtons.append(tab)
			// The slot is as wide as the bold label, so the strip doesn't move when a tab activates.
			slot = x + CGFloat(PixelText.width(title, font: .bold, pointsPerPixel: PixelTabButton.pointsPerPixel)) + Layout.tabPadding
		}
		tabUnderline.autoresizingMask = [.minYMargin]
		root.addSubview(tabUnderline)
	}

	// MARK: Panes

	/// A pane: a plain view with a vertical stack pinned to its top-left. No box.
	private func makePane(_ views: [NSView], spacing: [NSView: CGFloat] = [:]) -> NSView {
		let pane = NSView()
		let stack = NSStackView(views: views)
		stack.orientation = .vertical
		stack.alignment = .leading
		stack.spacing = 8
		for (view, gap) in spacing {
			stack.setCustomSpacing(gap, after: view)
		}
		stack.translatesAutoresizingMaskIntoConstraints = false
		pane.addSubview(stack)
		NSLayoutConstraint.activate([
			stack.topAnchor.constraint(equalTo: pane.topAnchor),
			stack.leadingAnchor.constraint(equalTo: pane.leadingAnchor, constant: Layout.margin),
			stack.trailingAnchor.constraint(lessThanOrEqualTo: pane.trailingAnchor, constant: -Layout.margin),
		])
		return pane
	}

	/// `view` moved right by `Layout.indent`, under a checkbox's title.
	private func indented(_ view: NSView) -> NSView {
		let container = NSView()
		view.translatesAutoresizingMaskIntoConstraints = false
		container.addSubview(view)
		NSLayoutConstraint.activate([
			view.topAnchor.constraint(equalTo: container.topAnchor),
			view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
			view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Layout.indent),
			view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
		])
		return container
	}

	private func makeGeneralPane() -> NSView {
		let textWidth = Layout.width - 2 * Layout.margin
		for label in [allowBlankTouchBarDescriptionLabel] {
			label.preferredMaxLayoutWidth = textWidth - Layout.indent
		}
		for label in [doubleControlDescriptionLabel, defaultTouchBarPresentationModeDesc] {
			label.preferredMaxLayoutWidth = textWidth
		}
		launchAtLoginNoteButton.target = self
		launchAtLoginNoteButton.action = #selector(openLoginItemsSettings)
		let allowBlank = indented(allowBlankTouchBarDescriptionLabel)
		let note = indented(launchAtLoginNoteButton)
		let failure = indented(launchAtLoginErrorLabel)
		let layoutRow = NSStackView(views: [
			makeLayoutChoice(button: layoutStyleWithControlStripButton, label: layoutStyleWithControlStripLabel,
							 marker: layoutStyleWithControlStripMarker, image: "layout-style-control-strip"),
			makeLayoutChoice(button: layoutStyleFullWidthButton, label: layoutStyleFullWidthLabel,
							 marker: layoutStyleFullWidthMarker, image: "layout-style-full-width"),
		])
		layoutRow.orientation = .horizontal
		layoutRow.alignment = .top
		layoutRow.spacing = 40
		let modeRow = NSStackView(views: [defaultTouchBarPresentationModeLabel, defaultTouchBarPresentationModePopUp])
		// The pop-up under its label, so the longest mode still fits the 600 pt window.
		modeRow.orientation = .vertical
		modeRow.alignment = .leading
		modeRow.spacing = 8
		let launchColumn = NSStackView(views: [launchAtLoginCheckbox, note, failure])
		launchColumn.orientation = .vertical
		launchColumn.alignment = .leading
		launchColumn.spacing = 4
		// Hidden notes take no room.
		launchColumn.detachesHiddenViews = true
		return makePane([
			generalTitleLabel, allowBlankTouchBarCheckbox, allowBlank, launchColumn,
			layoutStyleTitleLabel, layoutRow,
			doubleControlTitleLabel, doubleControlDescriptionLabel, modeRow, defaultTouchBarPresentationModeDesc,
		], spacing: [generalTitleLabel: 12, allowBlank: 8, launchColumn: 24, layoutStyleTitleLabel: 12, layoutRow: 24,
					 doubleControlTitleLabel: 8, doubleControlDescriptionLabel: 16])
	}

	/// One layout choice: the pixel picture of the bar at its native 160 x 22 pt, its name
	/// below, and the ▸ marker in the gutter when it is the current one.
	private func makeLayoutChoice(button: NSButton, label: NSTextField, marker: SelectionMarkerView, image: String) -> NSView {
		button.image = NSImage(named: image)
		button.imagePosition = .imageOnly
		button.imageScaling = .scaleNone
		button.isBordered = false
		button.bezelStyle = .regularSquare
		button.setButtonType(.momentaryChange)
		button.title = ""
		button.target = self
		button.action = #selector(didChangeLayoutStyle(for:))
		// The two pictures are a choice of one: VoiceOver reads them as radio buttons.
		button.setAccessibilityRole(.radioButton)
		let column = NSView()
		for view in [marker, button, label] as [NSView] {
			view.translatesAutoresizingMaskIntoConstraints = false
			column.addSubview(view)
		}
		NSLayoutConstraint.activate([
			button.widthAnchor.constraint(equalToConstant: Layout.thumbnail.width),
			button.heightAnchor.constraint(equalToConstant: Layout.thumbnail.height),
			button.topAnchor.constraint(equalTo: column.topAnchor),
			button.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: 16),
			button.trailingAnchor.constraint(equalTo: column.trailingAnchor),
			marker.widthAnchor.constraint(equalToConstant: marker.intrinsicContentSize.width),
			marker.heightAnchor.constraint(equalToConstant: marker.intrinsicContentSize.height),
			marker.leadingAnchor.constraint(equalTo: column.leadingAnchor),
			marker.topAnchor.constraint(equalTo: button.topAnchor, constant: 6),
			label.topAnchor.constraint(equalTo: button.bottomAnchor, constant: 8),
			label.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: -2),
			label.bottomAnchor.constraint(equalTo: column.bottomAnchor),
		])
		return column
	}

	private func makeWidgetsPane() -> NSView {
		widgetRows = widgetSource().map { widget in
			let row = PKWidgetCellView(selectable: false)
			row.configure(with: widget, selected: false)
			row.translatesAutoresizingMaskIntoConstraints = false
			row.heightAnchor.constraint(equalToConstant: PKWidgetCellView.height).isActive = true
			row.widthAnchor.constraint(equalToConstant: 360).isActive = true
			return row
		}
		customizeRowButton.target = self
		customizeRowButton.action = #selector(openRowCustomization)
		LookStyle.textButton(customizeRowButton)
		customizeRowButton.setAccessibilityLabel("Customize row")
		var spacing: [NSView: CGFloat] = [widgetsTitleLabel: 16]
		if let last = widgetRows.last {
			spacing[last] = 32
		}
		return makePane([widgetsTitleLabel] + widgetRows + [customizeRowButton], spacing: spacing)
	}

	private func makeCursorPane() -> NSView {
		makePane([cursorOptionsTitleLabel, enableMouseSupportCheckbox, showTrackingAreaCheckbox],
				 spacing: [cursorOptionsTitleLabel: 16, enableMouseSupportCheckbox: 16])
	}

	// MARK: Configure UI Elements

	private func configureUIElements() {
		/// Checkboxes
		for checkbox in [allowBlankTouchBarCheckbox, launchAtLoginCheckbox, enableMouseSupportCheckbox, showTrackingAreaCheckbox] {
			checkbox.target = self
			checkbox.action = #selector(didChangePreferencesOption(for:))
		}
		allowBlankTouchBarCheckbox.state = Preferences[.allowBlankTouchBar] == true ? .on : .off
		refreshLaunchAtLogin()
		showLaunchAtLoginFailure(false)
		enableMouseSupportCheckbox.state = Preferences[.mouseSupportEnabled] == true ? .on : .off
		showTrackingAreaCheckbox.state = Preferences[.showTrackingArea] == true ? .on : .off
		showTrackingAreaCheckbox.isEnabled = Preferences[.mouseSupportEnabled] == true
		/// Layout Style
		updateLayoutStyleUIElements()
		/// Default Touch Bar Presentation Mode
		defaultTouchBarPresentationModePopUp.target = self
		defaultTouchBarPresentationModePopUp.action = #selector(didChangeDefaultTouchBarPresentationMode(_:))
		updateDefaultPresentationModePopUpButton()
	}

	/// Shows what the login-item service says, whatever was asked.
	func refreshLaunchAtLogin() {
		let status = Preferences.loginItem.status
		launchAtLoginCheckbox.state = status == .disabled ? .off : .on
		launchAtLoginNoteButton.superview?.isHidden = status != .requiresApproval
		launchAtLoginNoteButton.isHidden = status != .requiresApproval
	}

	/// Shows or hides the short failure note under the Launch at login checkbox.
	private func showLaunchAtLoginFailure(_ failed: Bool) {
		launchAtLoginErrorLabel.superview?.isHidden = !failed
		launchAtLoginErrorLabel.isHidden = !failed
	}

	@objc private func openLoginItemsSettings() {
		Preferences.loginItem.openSettings()
	}

	@objc private func openRowCustomization() {
		AppController.shared.openRowCustomizationPalette()
	}

	private func localizeUIElements() {
		func text(_ field: NSTextField, _ key: String, _ style: (NSTextField) -> Void) {
			field.stringValue = key.localized.uppercased()
			style(field)
		}
		func checkbox(_ box: PixelCheckbox, _ key: String) {
			box.title = key.localized.uppercased()
		}
		text(generalTitleLabel, "preferences.general.title", LookStyle.header)
		checkbox(allowBlankTouchBarCheckbox, "preferences.general.allow-blank-touchbar.title")
		text(allowBlankTouchBarDescriptionLabel, "preferences.general.allow-blank-touchbar.desc", LookStyle.small)
		checkbox(launchAtLoginCheckbox, "preferences.general.launch-at-login")
		launchAtLoginNoteButton.title = "preferences.general.launch-at-login.approval".localized.uppercased()
		LookStyle.textButton(launchAtLoginNoteButton, size: 8)
		launchAtLoginNoteButton.setAccessibilityLabel("preferences.general.launch-at-login.approval".localized)
		text(launchAtLoginErrorLabel, "preferences.general.launch-at-login.failed", LookStyle.small)

		text(layoutStyleTitleLabel, "preferences.layout.title", LookStyle.header)
		layoutStyleWithControlStripLabel.stringValue = LayoutStyle.withControlStrip.title.uppercased()
		layoutStyleFullWidthLabel.stringValue = LayoutStyle.fullWidth.title.uppercased()
		layoutStyleWithControlStripButton.setAccessibilityLabel(LayoutStyle.withControlStrip.title)
		layoutStyleFullWidthButton.setAccessibilityLabel(LayoutStyle.fullWidth.title)

		text(doubleControlTitleLabel, "preferences.double-control.title", LookStyle.header)
		text(doubleControlDescriptionLabel, "preferences.double-control.desc", LookStyle.small)
		text(defaultTouchBarPresentationModeLabel, "preferences.default-touchbar.shows", LookStyle.item)
		LookStyle.popUp(defaultTouchBarPresentationModePopUp)
		text(defaultTouchBarPresentationModeDesc, "preferences.default-touchbar.desc", LookStyle.small)

		text(widgetsTitleLabel, "preferences.widgets.title", LookStyle.header)
		customizeRowButton.title = "preferences.widgets.customize-row".localized.uppercased()

		text(cursorOptionsTitleLabel, "preferences.cursor-options.title", LookStyle.header)
		checkbox(enableMouseSupportCheckbox, "preferences.cursor-options.enable-mouse-support")
		checkbox(showTrackingAreaCheckbox, "preferences.cursor-options.show-tracking-area")
	}

	private func updateDefaultPresentationModePopUpButton() {
		let mode: PresentationMode = Preferences[.userDefinedPresentationMode]
		let popUp = defaultTouchBarPresentationModePopUp
		popUp.removeAllItems()
		popUp.addItems(withTitles: PresentationMode.allCases.compactMap({ $0.title }))
		popUp.selectItem(withTitle: mode.title)
	}

	/// The current layout carries the ▸ marker and a bold near-white name; the other is dim.
	private func updateLayoutStyleUIElements() {
		let style: LayoutStyle = Preferences[.layoutStyle]
		let choices: [(LayoutStyle, NSTextField, SelectionMarkerView, NSButton)] = [
			(.withControlStrip, layoutStyleWithControlStripLabel, layoutStyleWithControlStripMarker, layoutStyleWithControlStripButton),
			(.fullWidth, layoutStyleFullWidthLabel, layoutStyleFullWidthMarker, layoutStyleFullWidthButton),
		]
		for (choice, label, marker, button) in choices {
			let selected = choice == style
			marker.isHidden = !selected
			button.setAccessibilityValue(NSNumber(value: selected ? 1 : 0))
			button.setAccessibilitySelected(selected)
			label.font = (selected ? PixelFont.bold : PixelFont.regular).nsFont(size: 8)
			label.textColor = (selected ? Palette.nearWhite : Palette.faceShade).nsColor
		}
	}

	// MARK: Actions

	@objc private func didChangeLayoutStyle(for button: NSButton) {
		let style: LayoutStyle
		switch button {
		case layoutStyleWithControlStripButton:
			style = .withControlStrip
		case layoutStyleFullWidthButton:
			style = .fullWidth
		default:
			return
		}
		guard Preferences[.layoutStyle] != style else {
			return
		}
		Preferences[.layoutStyle] = style.rawValue
		updateLayoutStyleUIElements()
		async(after: 0.4) {
			NotificationCenter.default.post(name: .shouldReloadRow, object: nil)
		}
	}

	@objc private func didChangeDefaultTouchBarPresentationMode(_ button: NSPopUpButton) {
		let presentationMode = PresentationMode.allCases.without(.undefined)[defaultTouchBarPresentationModePopUp.indexOfSelectedItem]
		if Preferences[.userDefinedPresentationMode] as PresentationMode != presentationMode {
			Preferences[.userDefinedPresentationMode] = presentationMode.rawValue
			// While the row is not up, the system bar is showing: apply the mode now.
			if !AppController.shared.isVisible {
				TouchBarHelper.setPresentationMode(to: presentationMode)
			}
		}
	}

	@objc private func didChangePreferencesOption(for button: PixelCheckbox) {
		let key: Preferences.Keys
		var shouldReloadRow: Bool = true
		let newValue = button.state == .on
		switch button {
		case allowBlankTouchBarCheckbox:
			key = .allowBlankTouchBar

		case launchAtLoginCheckbox:
			key = .launchAtLogin
			shouldReloadRow = false

		case enableMouseSupportCheckbox:
			key = .mouseSupportEnabled
			showTrackingAreaCheckbox.isEnabled = newValue

		case showTrackingAreaCheckbox:
			key = .showTrackingArea

		default:
			return
		}
		if key == .launchAtLogin {
			showLaunchAtLoginFailure(!Preferences.setLaunchAtLogin(newValue))
			refreshLaunchAtLogin()
		} else {
			Preferences[key] = newValue
		}
		if shouldReloadRow {
			async {
				NotificationCenter.default.post(name: .shouldReloadRow, object: nil)
			}
		}
	}

}
