//
//  VolumeWidget.swift
//  Touchbar Customizations
//
//  Volume on the row: a pixel speaker (0 to 3 waves by level) that shows mute and
//  toggles it on a tap, next to a 16-step pixel bar slid with a finger. The whole
//  fill is red only while the volume changes. The bar narrows next to the Control
//  Strip, down to the speaker alone when the row is full. Public CoreAudio through
//  the shared output source; event-driven, nothing runs while the row is inactive.
//

import AppKit
import Combine
import CoreAudio
import PockKit

/// The speaker: a 22 x 14 pt glyph on a full-height hit area, no bezel.
final class VolumeGlyphButton: NSButton {

	let glyphView = NSImageView()
	private(set) var glyph: [String] = []
	private(set) var glyphColor = Palette.lavender

	init() {
		super.init(frame: NSRect(x: 0, y: 0, width: VolumeBarView.hitStart, height: VolumeWidget.height))
		title = ""
		image = nil
		isBordered = false
		bezelStyle = .regularSquare
		setButtonType(.momentaryChange)
		glyphView.imageScaling = .scaleNone
		glyphView.imageAlignment = .alignLeft
		glyphView.imageFrameStyle = .none
		glyphView.isEditable = false
		glyphView.setAccessibilityElement(false)
		glyphView.frame = NSRect(x: 0, y: VolumeWidget.glyphBottom, width: VolumeGlyphs.cellWidth, height: VolumeGlyphs.cellHeight)
		addSubview(glyphView)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override var isFlipped: Bool {
		return false
	}

	func setGlyph(_ rows: [String], color: PixelColor) {
		guard rows != glyph || color != glyphColor || glyphView.image == nil else {
			return
		}
		glyph = rows
		glyphColor = color
		glyphView.image = NowPlayingGlyphs.image(rows, color: color)
	}

	/// The glyph never takes the click: the whole button does.
	override func hitTest(_ point: NSPoint) -> NSView? {
		guard isHidden == false, frame.contains(point) else {
			return nil
		}
		return self
	}

}

/// The widget's own view; reports when it enters or leaves a window.
final class VolumeContainerView: NSView {

	var windowDidChange: (() -> Void)?

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		windowDidChange?()
	}

}

final class VolumeWidget: NSObject, PKWidget {

	static let identifier: String = BuiltInWidgets.volumeIdentifier
	static let height: CGFloat = 30
	/// Bottom edge of the glyph: rows y = 8...22 pt from the top, as the Now Playing glyphs.
	static let glyphBottom: CGFloat = 8
	/// A listener value further than this from the shown one is a change from elsewhere.
	static let changeThreshold: Float = 0.001

	/// The row's layout and the width of everything else on it.
	typealias Budget = () -> (layout: LayoutStyle, widthWithoutVolume: CGFloat)

	/// Reads the layout, the Launcher apps, the covers switch, the widgets turned off,
	/// the items on the saved row and whether this Mac has a battery.
	static let currentBudget: Budget = makeBudget(hasBattery: { BatterySource.shared.read().hasBattery })

	/// The budget from the current preferences, with `hasBattery` (called only when the
	/// Battery is on the row) saying whether this Mac has one. Tests pass their own reading.
	static func makeBudget(hasBattery: @escaping () -> Bool) -> Budget {
		return {
			let row = currentRow()
			return (row.layout, RowBudget.widthWithoutVolume(layout: row.layout, launcherApps: row.apps,
															 coversOn: row.covers, disabled: row.disabled, onRow: row.onRow,
															 discordInstalled: { DiscordLauncher.shared.isInstalled },
															 voiceStatusOn: row.voice, hasBattery: hasBattery))
		}
	}

	/// Whether the Battery shows its percentage on the current row: the same inputs as
	/// `currentBudget`, so the Battery and Volume agree on the room.
	static func currentBatteryShowsPercent() -> Bool {
		let row = currentRow()
		let others = RowBudget.widthWithoutVolumeAndBattery(layout: row.layout, launcherApps: row.apps,
															coversOn: row.covers, disabled: row.disabled, onRow: row.onRow,
															discordInstalled: { DiscordLauncher.shared.isInstalled },
															voiceStatusOn: row.voice)
		return RowBudget.batteryShowsPercent(layout: row.layout, widthWithoutBattery: others)
	}

	private static func currentRow() -> (layout: LayoutStyle, apps: Int, covers: Bool, voice: Bool,
										  disabled: Set<String>, onRow: Set<String>?) {
		let layout: LayoutStyle = Preferences[.layoutStyle]
		let apps = LauncherStore().apps().filter { $0.url != nil }.count
		let covers: Bool = Preferences[.spotifyCoversEnabled]
		let voice: Bool = Preferences[.discordVoiceStatusEnabled]
		let disabled = Set(Preferences[.disabledWidgets] as [String])
		let onRow = RowBudget.savedRow(in: Preferences.store).map(Set.init)
		return (layout, apps, covers, voice, disabled, onRow)
	}

	var customizationLabel: String = "Volume"
	var view: NSView!

	let glyphButton = VolumeGlyphButton()
	let barView = VolumeBarView(frame: .zero)

	private(set) var style: VolumeStyle
	/// The level the bar shows (0...16).
	private(set) var shownLevel = 0
	var glyphRows: [String] { glyphButton.glyph }
	var glyphColor: PixelColor { glyphButton.glyphColor }
	var isRed: Bool { highlight.isRed }
	/// True between subscribing to the source and cancelling.
	private(set) var isRunning = false

	private let source: OutputVolumeControlling
	private let activity: RowActivity
	private let highlight: VolumeChangeHighlight
	private let budget: Budget
	private let notificationCenter: NotificationCenter
	/// What is drawn: the source's state, apart from the level while a finger is down.
	private var shown: OutputVolumeState
	/// The exact volume behind `shownLevel` (what was last read or written).
	private var shownVolume: Float?
	private var isDragging = false
	/// True while subscribing: the source re-reads then, and what it delivers is adopted
	/// without red (the volume may have changed while the widget was off).
	private var isStarting = false
	/// The device the finger started on; a different one is applied when it lifts.
	private var dragDevice: AudioObjectID?
	private var unmuteAsked = false
	/// The latest listener value during a drag, applied when the finger lifts.
	private var pendingState: OutputVolumeState?
	private var widthConstraint: NSLayoutConstraint!
	private var subscription: AnyCancellable?
	private var activityObserver: NSObjectProtocol?
	private var settingsObservers: [NSObjectProtocol] = []

	private var isAdjustable: Bool { shown.hasDevice && shown.canSetVolume && shown.volume != nil }

	init(source: OutputVolumeControlling,
		 activity: RowActivity,
		 scheduler: BuddyScheduling,
		 budget: @escaping Budget,
		 notificationCenter: NotificationCenter = .default) {
		self.source = source
		self.activity = activity
		self.highlight = VolumeChangeHighlight(scheduler: scheduler)
		self.budget = budget
		self.notificationCenter = notificationCenter
		let current = budget()
		self.style = RowBudget.volumeStyle(layout: current.layout, widthWithoutVolume: current.widthWithoutVolume)
		self.shown = source.state
		self.shownVolume = source.state.volume
		super.init()
		shownLevel = shownVolume.map(VolumeSteps.level(for:)) ?? 0
		highlight.onChange = { [weak self] _ in
			self?.refresh()
		}
		buildView()
		applyStyle()
		refresh()
		observe()
	}

	/// Nothing starts here: the loader creates every widget in the test host too, and
	/// Customize creates widgets that never reach the row.
	required convenience override init() {
		self.init(source: OutputVolumeSource.default,
				  activity: .shared,
				  scheduler: TimerBuddyScheduler.makeDefault(),
				  budget: VolumeWidget.currentBudget)
	}

	deinit {
		subscription?.cancel()
		highlight.cancel()
		if let activityObserver {
			activity.notificationCenter.removeObserver(activityObserver)
		}
		settingsObservers.forEach { notificationCenter.removeObserver($0) }
	}

	// MARK: View

	private func buildView() {
		let container = VolumeContainerView(frame: NSRect(x: 0, y: 0, width: style.width, height: VolumeWidget.height))
		container.windowDidChange = { [weak self] in
			self?.updateRunning()
		}
		container.translatesAutoresizingMaskIntoConstraints = false
		widthConstraint = container.widthAnchor.constraint(equalToConstant: style.width)
		NSLayoutConstraint.activate([
			widthConstraint,
			container.heightAnchor.constraint(equalToConstant: VolumeWidget.height)
		])
		glyphButton.target = self
		glyphButton.action = #selector(glyphButtonPressed)
		container.addSubview(glyphButton)
		barView.onTouch = { [weak self] phase, x in
			self?.barTouched(phase, x: x)
		}
		barView.onIncrement = { [weak self] in
			self?.step(by: 1) ?? false
		}
		barView.onDecrement = { [weak self] in
			self?.step(by: -1) ?? false
		}
		container.setAccessibilityElement(true)
		container.setAccessibilityRole(.group)
		container.setAccessibilityLabel(customizationLabel)
		view = container
	}

	/// Width, hit areas and whether the bar is in the tree.
	private func applyStyle() {
		widthConstraint.constant = style.width
		view.setFrameSize(NSSize(width: style.width, height: VolumeWidget.height))
		if style == .glyphOnly {
			glyphButton.frame = NSRect(x: 0, y: 0, width: VolumeGlyphs.cellWidth, height: VolumeWidget.height)
			if isDragging {
				isDragging = false
				highlight.dragEnded()
			}
			barView.removeFromSuperview()
		} else {
			glyphButton.frame = NSRect(x: 0, y: 0, width: VolumeBarView.hitStart, height: VolumeWidget.height)
			barView.frame = NSRect(x: VolumeBarView.hitStart, y: 0, width: style.width - VolumeBarView.hitStart,
								   height: VolumeWidget.height)
			if barView.superview !== view {
				view.addSubview(barView)
			}
		}
	}

	/// The layout, the Launcher apps, the covers switch or the widgets on the row changed.
	func budgetDidChange() {
		let current = budget()
		let next = RowBudget.volumeStyle(layout: current.layout, widthWithoutVolume: current.widthWithoutVolume)
		guard next != style else {
			return
		}
		style = next
		applyStyle()
		refresh()
	}

	/// Draws `shown` and `shownLevel`.
	private func refresh() {
		let tone: VolumeBarTone
		if !isAdjustable {
			tone = .unavailable
		} else if highlight.isRed {
			tone = .changing
		} else if shown.isMuted {
			tone = .muted
		} else {
			tone = .idle
		}
		barView.update(style: style, level: shownLevel, tone: tone)

		if shown.hasDevice && shown.isMuted {
			glyphButton.setGlyph(NowPlayingGlyphs.mute, color: Palette.faceShade)
		} else if !isAdjustable {
			glyphButton.setGlyph(VolumeGlyphs.speaker(waves: 0), color: Palette.hood)
		} else {
			glyphButton.setGlyph(VolumeGlyphs.speaker(waves: VolumeSteps.waves(for: shownLevel)), color: Palette.lavender)
		}

		let label: String
		if !shown.canMute || !shown.hasDevice {
			label = "Mute not available"
		} else {
			label = shown.isMuted ? "Unmute" : "Mute"
		}
		glyphButton.setAccessibilityLabel(label)
		let value: String
		if isAdjustable, let shownVolume {
			value = "\(Int((shownVolume * 100).rounded()))%"
		} else {
			value = "Not adjustable"
		}
		barView.setAccessibilityValue(value)
		view.setAccessibilityValue(value)
	}

	// MARK: Source

	private func receive(_ next: OutputVolumeState) {
		if isDragging {
			// The finger wins over the level; everything else shows at once.
			pendingState = next
			shown = next
			if !isAdjustable {
				isDragging = false
				pendingState = nil
				highlight.dragEnded()
				shownVolume = next.volume
				shownLevel = next.volume.map(VolumeSteps.level(for:)) ?? 0
			}
			refresh()
			return
		}
		let changedElsewhere = !isStarting && isChange(from: shown, to: next)
		shown = next
		shownVolume = next.volume
		shownLevel = next.volume.map(VolumeSteps.level(for:)) ?? 0
		if changedElsewhere {
			highlight.valueChanged()
		}
		refresh()
	}

	/// A new volume on the same adjustable device; not a device switch, a mute toggle or
	/// the volume becoming readable.
	private func isChange(from old: OutputVolumeState, to next: OutputVolumeState) -> Bool {
		guard old.hasDevice, next.hasDevice, old.device == next.device, old.canSetVolume, next.canSetVolume,
			  let before = shownVolume, let after = next.volume else {
			return false
		}
		return abs(after - before) > VolumeWidget.changeThreshold
	}

	// MARK: Touches

	/// A touch on the bar, x in widget coordinates.
	func barTouched(_ phase: VolumeTouchPhase, x: CGFloat) {
		switch phase {
		case .began:
			guard isAdjustable, style != .glyphOnly else {
				return
			}
			isDragging = true
			dragDevice = shown.device
			unmuteAsked = false
			pendingState = nil
			highlight.dragBegan()
			setLevel(VolumeSteps.level(atX: x, barWidth: style.barWidth))
		case .moved:
			guard isDragging else {
				return
			}
			setLevel(VolumeSteps.level(atX: x, barWidth: style.barWidth))
		case .ended, .cancelled:
			guard isDragging else {
				return
			}
			isDragging = false
			// The finger's level stays: a listener value from during the drag is usually the
			// echo of an earlier step. Only a new device brings its own level.
			if let pendingState {
				self.pendingState = nil
				shown = pendingState
				if pendingState.device != dragDevice {
					shownVolume = pendingState.volume
					shownLevel = pendingState.volume.map(VolumeSteps.level(for:)) ?? 0
				}
			}
			highlight.dragEnded()
			refresh()
		}
	}

	/// Writes only when the level changes; a slide while muted unmutes first.
	private func setLevel(_ level: Int) {
		guard level != shownLevel else {
			refresh()
			return
		}
		if shown.isMuted && !unmuteAsked {
			unmuteAsked = true
			source.setMuted(false)
		}
		let scalar = VolumeSteps.scalar(for: level)
		source.setVolume(scalar)
		shownLevel = level
		shownVolume = scalar
		refresh()
	}

	/// VoiceOver's increment and decrement: one step, shown red for a moment like a key press.
	private func step(by delta: Int) -> Bool {
		guard isAdjustable, !isDragging else {
			return false
		}
		let level = min(VolumeSteps.count, max(0, shownLevel + delta))
		guard level != shownLevel else {
			return true
		}
		unmuteAsked = false
		highlight.valueChanged()
		setLevel(level)
		return true
	}

	@objc private func glyphButtonPressed() {
		glyphTapped()
	}

	/// Toggles mute when the device can be muted.
	func glyphTapped() {
		guard shown.hasDevice, shown.canMute else {
			return
		}
		source.setMuted(!shown.isMuted)
	}

	// MARK: Running

	/// Runs only while the row is active and the widget's view is on it (in a window).
	private func updateRunning() {
		if activity.isActive && view?.window != nil {
			start()
		} else {
			stop()
		}
	}

	private func start() {
		guard !isRunning else {
			return
		}
		isRunning = true
		isStarting = true
		subscription = source.observeVolume { [weak self] state in
			self?.onMain { $0.receive(state) }
		}
		isStarting = false
		// The current state at once, with no red.
		let state = source.state
		shown = state
		shownVolume = state.volume
		shownLevel = state.volume.map(VolumeSteps.level(for:)) ?? 0
		refresh()
	}

	private func stop() {
		guard isRunning else {
			return
		}
		isRunning = false
		subscription?.cancel()
		subscription = nil
		isDragging = false
		pendingState = nil
		highlight.cancel()
		refresh()
	}

	// MARK: Observers

	private func observe() {
		activityObserver = activity.notificationCenter.addObserver(
			forName: .rowActivityDidChange, object: activity, queue: nil) { [weak self] _ in
			self?.onMain { $0.updateRunning() }
		}
		// The same signals as Now Playing's live resize, plus the widgets turned on or off
		// (`WidgetToggles` posts `.shouldReloadRow`) and items added or removed with Customize.
		for name in [NSNotification.Name.shouldReloadRow, .launcherAppsDidChange, .spotifyCoversDidChange,
					 .rowItemsDidChange, .discordVoiceStatusDidChange] {
			settingsObservers.append(notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
				self?.onMain { $0.budgetDidChange() }
			})
		}
	}

	/// Notifications may arrive on any thread; the views and the timer live on main.
	private func onMain(_ block: @escaping (VolumeWidget) -> Void) {
		if Thread.isMainThread {
			block(self)
		} else {
			DispatchQueue.main.async { [weak self] in
				if let self {
					block(self)
				}
			}
		}
	}

}
