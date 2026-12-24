//
//  PixelClockWidget.swift
//  Touchbar Customizations
//
//  The MascotClock-style clock: HH:MM in near-white, the seconds in red, in a
//  fixed 135 x 30 pt item (digits at x 0-131, then a 4 pt right margin), with the
//  date (MON 21) in lavender above the seconds. It ticks once a second, and only
//  while the row can be seen (`RowActivity`) and the clock is on it (in a window).
//  No animation: the digits just swap.
//

import AppKit
import PockKit

final class PixelClockWidget: NSObject, PKWidget {

	static let identifier: String = BuiltInWidgets.clockIdentifier
	static let size = NSSize(width: 135, height: 30)
	/// Bottom edge of both images. A 15 pt cap can't be centred on a whole point in 30 pt.
	static let bottom: CGFloat = 7
	/// Between the minutes image and the seconds image.
	static let gap: CGFloat = 4
	/// Between the seconds' top and the date, and the date's right edge.
	static let dateGap: CGFloat = 2
	/// The seconds' right edge.
	static let dateRight: CGFloat = 131

	var customizationLabel: String = "Clock"
	var view: NSView!

	let mainView = PixelClockWidget.makeImageView()
	let secondsView = PixelClockWidget.makeImageView()
	/// `MON 21`, right-aligned to the seconds, 2 pt above them.
	let dateView = PixelClockWidget.makeImageView()

	/// The one-shot tick timer; nil while the row is inactive or the clock is off it.
	private(set) var timer: Timer?
	private(set) var lastMain: String?
	private(set) var lastSeconds: String?
	private(set) var lastDate: String?
	/// Times the date image was drawn (once per day, plus the first draw).
	private(set) var dateRedraws = 0

	private let activity: RowActivity
	private let now: () -> Date
	private let calendar: Calendar
	private let uses24HourProvider: () -> Bool
	private var uses24Hour: Bool
	private let notificationCenter: NotificationCenter
	private var observers: [NSObjectProtocol] = []
	private var activityObserver: NSObjectProtocol?

	init(activity: RowActivity,
		 now: @escaping () -> Date = { Date() },
		 calendar: Calendar = .autoupdatingCurrent,
		 uses24Hour: @escaping () -> Bool = { ClockFormatter.uses24Hour() },
		 notificationCenter: NotificationCenter = .default) {
		self.activity = activity
		self.now = now
		self.calendar = calendar
		self.uses24HourProvider = uses24Hour
		self.uses24Hour = uses24Hour()
		self.notificationCenter = notificationCenter
		super.init()
		buildView()
		observe()
		// Draw once whatever the state, so a cached row never shows an empty clock.
		redraw()
		if shouldTick {
			arm()
		}
	}

	required convenience override init() {
		self.init(activity: .shared)
	}

	deinit {
		timer?.invalidate()
		observers.forEach { notificationCenter.removeObserver($0) }
		if let activityObserver {
			activity.notificationCenter.removeObserver(activityObserver)
		}
	}

	// MARK: View

	private static func makeImageView() -> NSImageView {
		let imageView = NSImageView()
		imageView.imageScaling = .scaleNone
		imageView.imageAlignment = .alignBottomLeft
		imageView.imageFrameStyle = .none
		imageView.isEditable = false
		return imageView
	}

	private func buildView() {
		let container = WindowReportingView(frame: NSRect(origin: .zero, size: PixelClockWidget.size))
		container.windowDidChange = { [weak self] in
			self?.activityDidChange()
		}
		container.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			container.widthAnchor.constraint(equalToConstant: PixelClockWidget.size.width),
			container.heightAnchor.constraint(equalToConstant: PixelClockWidget.size.height)
		])
		let mainWidth = CGFloat(ClockCells.mainWidth * ClockCells.mainPointsPerPixel)
		let secondsWidth = CGFloat(ClockCells.secondsWidth * ClockCells.secondsPointsPerPixel)
		let rows = CGFloat(PixelText.rows)
		mainView.frame = NSRect(x: 0, y: PixelClockWidget.bottom,
								width: mainWidth, height: rows * CGFloat(ClockCells.mainPointsPerPixel))
		secondsView.frame = NSRect(x: mainWidth + PixelClockWidget.gap, y: PixelClockWidget.bottom,
								   width: secondsWidth, height: rows * CGFloat(ClockCells.secondsPointsPerPixel))
		// The date's frame is set to its image's size, right-aligned to the seconds, when drawn.
		dateView.frame = NSRect(x: PixelClockWidget.dateRight, y: PixelClockWidget.bottom + 10 + PixelClockWidget.dateGap,
								width: 0, height: rows)
		dateView.imageAlignment = .alignBottomRight
		container.addSubview(dateView)
		container.addSubview(mainView)
		container.addSubview(secondsView)
		container.setAccessibilityElement(true)
		container.setAccessibilityRole(.staticText)
		container.setAccessibilityLabel(customizationLabel)
		view = container
	}

	// MARK: Drawing

	/// Customize snapshots the view; a clock off the row is not ticking, so redraw first.
	func prepareForCustomization() {
		redraw()
	}

	/// Re-renders only the image whose string changed. The 12/24-hour setting is
	/// re-read whenever the minutes change, in case the system switch posts nothing.
	private func redraw() {
		let date = now()
		var parts = ClockFormatter.parts(for: date, calendar: calendar, uses24Hour: uses24Hour)
		if parts.main != lastMain {
			let latest = uses24HourProvider()
			if latest != uses24Hour {
				uses24Hour = latest
				parts = ClockFormatter.parts(for: date, calendar: calendar, uses24Hour: uses24Hour)
			}
		}
		if parts.main != lastMain {
			lastMain = parts.main
			mainView.image = ClockCells.mainImage(parts.main)
		}
		if parts.seconds != lastSeconds {
			lastSeconds = parts.seconds
			secondsView.image = ClockCells.secondsImage(parts.seconds)
		}
		// The date is rebuilt only when the day changes (the text is cheap to compare, so a
		// wake after midnight or a clock change is caught by the next redraw).
		let dateText = ClockCells.dateText(date, calendar: calendar)
		if dateText != lastDate {
			lastDate = dateText
			dateRedraws += 1
			let image = ClockCells.dateImage(dateText)
			dateView.image = image
			// Right-aligned to the seconds' right edge (x 131), 2 pt above their top.
			dateView.frame = NSRect(x: PixelClockWidget.dateRight - image.size.width, y: dateView.frame.minY,
									width: image.size.width, height: image.size.height)
		}
		view.setAccessibilityValue(dateText + " " + parts.main + parts.seconds)
	}

	// MARK: Timer

	/// Ticks only while the row is active and the clock's view is on it (in a window).
	private var shouldTick: Bool {
		activity.isActive && view?.window != nil
	}

	/// One shot at the next whole second; each tick re-arms from the time at fire.
	private func arm() {
		timer?.invalidate()
		let next = floor(now().timeIntervalSinceReferenceDate) + 1
		let timer = Timer(fire: Date(timeIntervalSinceReferenceDate: next), interval: 0, repeats: false) { [weak self] _ in
			self?.tick()
		}
		timer.tolerance = 0.1
		// .common: keep ticking while a menu-bar menu is open.
		RunLoop.main.add(timer, forMode: .common)
		self.timer = timer
	}

	private func stop() {
		timer?.invalidate()
		timer = nil
	}

	private func tick() {
		redraw()
		if shouldTick {
			arm()
		} else {
			stop()
		}
	}

	// MARK: Observers

	private func observe() {
		activityObserver = activity.notificationCenter.addObserver(
			forName: .rowActivityDidChange, object: activity, queue: nil) { [weak self] _ in
			self?.onMain { $0.activityDidChange() }
		}
		let clockChanges: [Notification.Name] = [.NSSystemClockDidChange, .NSSystemTimeZoneDidChange, .NSCalendarDayChanged]
		observers = clockChanges.map { name in
			notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
				self?.onMain { $0.timeDidChange() }
			}
		}
		observers.append(notificationCenter.addObserver(
			forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
			self?.onMain { $0.localeDidChange() }
		})
	}

	/// System notifications may arrive on any thread; the views and timer live on main.
	private func onMain(_ block: @escaping (PixelClockWidget) -> Void) {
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

	/// The row's activity changed, or the clock entered or left a window.
	private func activityDidChange() {
		guard shouldTick else {
			stop()
			return
		}
		uses24Hour = uses24HourProvider()
		redraw()
		arm()
	}

	/// Clock set or time zone changed (the calendar is `autoupdatingCurrent`): redraw now, re-arm.
	private func timeDidChange() {
		stop()
		redraw()
		if shouldTick {
			arm()
		}
	}

	private func localeDidChange() {
		uses24Hour = uses24HourProvider()
		timeDidChange()
	}

}
