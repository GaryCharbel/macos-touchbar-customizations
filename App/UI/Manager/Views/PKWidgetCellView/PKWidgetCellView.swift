//
//  PKWidgetCellView.swift
//  Pock
//
//  Created by Pierluigi Galdi on 11/01/21.
//  Copyright © 2021 Pierluigi Galdi. All rights reserved.
//
//  Touchbar Customizations: one widget's row, built in code in the pixel look. The ▸ marker
//  (selected row in the Widgets manager), the on/off switch, ON/OFF in 8 pt and the name.
//  Used by the Widgets manager list and by the WIDGETS tab of Preferences.
//

import AppKit

internal final class PKWidgetCellView: NSTableCellView {

	static let height: CGFloat = 32

	let marker = SelectionMarkerView()
	let toggle = PixelSwitch()
	let stateLabel = NSTextField(labelWithString: "")
	let nameLabel = NSTextField(labelWithString: "")

	private(set) var widgetIdentifier = ""
	private var widgetName = ""
	private var isSelected = false

	/// In the Widgets manager a row can be selected; in Preferences none is.
	let selectable: Bool

	init(selectable: Bool) {
		self.selectable = selectable
		super.init(frame: NSRect(x: 0, y: 0, width: 320, height: Self.height))
		textField = nameLabel
		toggle.target = self
		toggle.action = #selector(didToggle)
		nameLabel.lineBreakMode = .byTruncatingTail
		stateLabel.setAccessibilityElement(false)
		for view in [marker, toggle, stateLabel, nameLabel] as [NSView] {
			view.translatesAutoresizingMaskIntoConstraints = false
			addSubview(view)
		}
		// Rows that can't be selected need no gutter for the marker.
		let gutter: CGFloat = selectable ? 16 : 0
		NSLayoutConstraint.activate([
			marker.leadingAnchor.constraint(equalTo: leadingAnchor),
			marker.centerYAnchor.constraint(equalTo: centerYAnchor),
			marker.widthAnchor.constraint(equalToConstant: marker.intrinsicContentSize.width),
			marker.heightAnchor.constraint(equalToConstant: marker.intrinsicContentSize.height),
			toggle.leadingAnchor.constraint(equalTo: leadingAnchor, constant: gutter),
			toggle.centerYAnchor.constraint(equalTo: centerYAnchor),
			toggle.widthAnchor.constraint(equalToConstant: toggle.intrinsicContentSize.width),
			toggle.heightAnchor.constraint(equalToConstant: toggle.intrinsicContentSize.height),
			stateLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: gutter + 36),
			stateLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
			nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: gutter + 68),
			nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
			nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
		])
		nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		// Not a row of its own: in the manager the table's row view is the row, and in
		// Preferences there is no table. A nested row role hid the switch from VoiceOver and
		// System Events, so the cell is no element and the switch, named after the widget,
		// is what they reach. The name label would only repeat that name.
		setAccessibilityElement(false)
		nameLabel.setAccessibilityElement(false)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	func configure(with widget: PKWidgetInfo, selected: Bool) {
		widgetIdentifier = widget.bundleIdentifier
		widgetName = widget.name
		isSelected = selectable && selected
		nameLabel.stringValue = widget.name.uppercased()
		toggle.setAccessibilityLabel(widget.name)
		toggle.isOn = WidgetToggles.isEnabled(widget.bundleIdentifier)
		refresh()
	}

	/// Colours and weights from the state: selected is bold near-white with the marker;
	/// an enabled name is lavender in the list (near-white in Preferences); off is dim.
	private func refresh() {
		let on = toggle.isOn
		marker.isHidden = !isSelected
		stateLabel.stringValue = (on ? "widgets.state.on" : "widgets.state.off").localized.uppercased()
		LookStyle.small(stateLabel)
		stateLabel.textColor = (on ? Palette.lavender : Palette.faceShade).nsColor
		nameLabel.font = (isSelected ? PixelFont.bold : PixelFont.regular).nsFont(size: 16)
		let color: PixelColor
		if isSelected {
			color = Palette.nearWhite
		} else if !on {
			color = Palette.faceShade
		} else {
			color = selectable ? Palette.lavender : Palette.nearWhite
		}
		nameLabel.textColor = color.nsColor
	}

	@objc private func didToggle() {
		refresh()
		WidgetToggles.setEnabled(widgetIdentifier, toggle.isOn)
	}
}
