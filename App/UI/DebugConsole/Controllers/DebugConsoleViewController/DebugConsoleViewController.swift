//
//  DebugConsoleViewController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 26/06/21.
//

import Cocoa

class DebugConsoleViewController: NSViewController {
    
    // MARK: Core
    
    private lazy var lock = NSRecursiveLock()
    
    // MARK: UI Elements
    
    @IBOutlet private weak var textView: NSTextViewWithShortcuts!
    @IBOutlet private weak var floatingWindowButton: NSButton!
    @IBOutlet private weak var showOnLaunchCheckbox: NSButton!
    @IBOutlet private weak var filterTextField: NSFilterTextField!
    @IBOutlet private weak var autoScrollButton: NSButton!
    @IBOutlet private weak var clearButton: NSButton!

    /// The console's title, in Silkscreen (the window's title is hidden; this one is drawn
    /// below the traffic lights).
    internal private(set) var titleLabel = NSTextField(labelWithString: "")
    /// Replaces the xib's system checkbox (kept hidden): a pixel switch and its label.
    internal let showOnLaunchSwitch = PixelSwitch()
    private let showOnLaunchLabel = NSButton(title: "", target: nil, action: nil)
    /// Room under the transparent title bar for the traffic lights.
    static let titleBarInset: CGFloat = 28
    private var isListeningForConsoleEvents = false
    
    // MARK: Data
    
    private lazy var filterQuery: String = "" {
        didSet {
            updateTextViewWithData("")
        }
    }
    private var logsData: [String] = []
    
    // MARK: Variables
    
    private var isFloatingWindow: Bool {
        get {
            return view.window?.level == .mainMenu
        }
        set {
            view.window?.level = newValue ? .mainMenu : .normal
            refreshToggleTitles()
        }
    }
    
    private var isAutoScrollEnabled: Bool = true {
        didSet {
            if isAutoScrollEnabled {
                textView.scrollToEndOfDocument(self)
            }
            refreshToggleTitles()
        }
    }
    
    // MARK: Overrides
    
    override var title: String? {
        get {
            return "Touchbar Customizations • Debug Console"
        }
        set {
            view.window?.title = newValue ?? ""
        }
    }
    
    deinit {
        Roger.debug("** deinit **")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        styleConsole()
    }
    
    override func viewWillAppear() {
        super.viewWillAppear()
        configureUIElements()
        // Capturing stdout and stderr is a process-wide change: only once the console is shown.
        if !isListeningForConsoleEvents {
            isListeningForConsoleEvents = true
            startListeningForConsoleEvents()
        }
    }
    
    private func configureUIElements() {
        // TextView: the log stays monospaced for legibility.
        textView.textContainerInset.height = 4
        textView.isEditable = false
        textView.backgroundColor = .clear
        textView.font = NSFont(name: "Menlo", size: 12)
        textView.textColor = Palette.nearWhite.nsColor
        showOnLaunchSwitch.isOn = Preferences[.showDebugConsoleOnLaunch]
        refreshToggleTitles()
    }

    // MARK: The look: Silkscreen, violet and lavender, no boxes, text buttons only

    private func styleConsole() {
        view.wantsLayer = true
        view.layer?.backgroundColor = Palette.outline.cgColor
        // No separators or boxes.
        view.findViews(subclassOf: NSBox.self).forEach { $0.removeFromSuperview() }
        // Icon-only buttons became text buttons, each with an accessibility label.
        let toggles: [(NSButton, String, String)] = [
            (floatingWindowButton, "debug.console.float", "debug.console.floating-window"),
            (autoScrollButton, "debug.console.scroll", "debug.console.scroll-automatically"),
            (clearButton, "debug.console.clear", "debug.console.clear-console"),
        ]
        for (button, _, label) in toggles {
            button.image = nil
            button.imagePosition = .noImage
            LookStyle.textButton(button)
            button.toolTip = label.localized
            button.setAccessibilityLabel(label.localized)
        }
        installShowOnLaunchSwitch()
        refreshToggleTitles()
        addTopBar()
    }

    /// The system checkbox becomes a `PixelSwitch` plus a near-white 16 pt label that also
    /// toggles it (as in the Widgets manager rows).
    private func installShowOnLaunchSwitch() {
        showOnLaunchCheckbox.isHidden = true
        showOnLaunchCheckbox.action = nil
        guard let row = showOnLaunchCheckbox.superview as? NSStackView,
              let index = row.arrangedSubviews.firstIndex(of: showOnLaunchCheckbox) else {
            return
        }
        let title = "debug.console.show-on-launch".localized
        showOnLaunchSwitch.target = self
        showOnLaunchSwitch.action = #selector(showOnLaunchToggled)
        showOnLaunchSwitch.setAccessibilityLabel(title)
        showOnLaunchSwitch.isOn = Preferences[.showDebugConsoleOnLaunch]
        showOnLaunchLabel.isBordered = false
        showOnLaunchLabel.bezelStyle = .regularSquare
        showOnLaunchLabel.setButtonType(.momentaryChange)
        showOnLaunchLabel.attributedTitle = NSAttributedString(
            string: title.uppercased(),
            attributes: [.font: PixelFont.regular.nsFont(size: 16), .foregroundColor: Palette.nearWhite.nsColor])
        showOnLaunchLabel.target = self
        showOnLaunchLabel.action = #selector(showOnLaunchLabelClicked)
        showOnLaunchLabel.setAccessibilityLabel(title)
        let pair = NSStackView(views: [showOnLaunchSwitch, showOnLaunchLabel])
        pair.orientation = .horizontal
        pair.alignment = .centerY
        pair.spacing = 8
        row.insertArrangedSubview(pair, at: index)
    }

    @objc private func showOnLaunchToggled() {
        Preferences[.showDebugConsoleOnLaunch] = showOnLaunchSwitch.isOn
    }

    @objc private func showOnLaunchLabelClicked() {
        showOnLaunchSwitch.toggle()
    }

    /// The title and the three actions that used to live in the Debug... submenu.
    private func addTopBar() {
        titleLabel.stringValue = "debug.console.title".localized.uppercased()
        LookStyle.title(titleLabel)
        let actions: [(String, Selector)] = [
            ("debug.console.reload-widgets", #selector(reloadWidgets)),
            ("debug.console.toggle-touch-bar", #selector(toggleTouchBarVisibility)),
            ("debug.console.relaunch", #selector(relaunch)),
        ]
        let bar = NSStackView(views: [titleLabel])
        bar.orientation = .horizontal
        bar.alignment = .centerY
        bar.spacing = 24
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        for (key, selector) in actions {
            let button = NSButton(title: key.localized.uppercased(), target: self, action: selector)
            LookStyle.textButton(button)
            LookStyle.setTitle(key.localized.uppercased(), on: button)
            button.setAccessibilityLabel(key.localized)
            bar.addArrangedSubview(button)
        }
        var anchor: NSView = floatingWindowButton
        while let parent = anchor.superview, (parent as? NSStackView)?.orientation != .vertical {
            anchor = parent
        }
        guard let root = anchor.superview as? NSStackView else {
            return
        }
        root.insertArrangedSubview(bar, at: 0)
        // The window's content runs under its transparent title bar.
        root.edgeInsets.top += DebugConsoleViewController.titleBarInset
        bar.heightAnchor.constraint(equalToConstant: 40).isActive = true
        bar.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }

    /// An active toggle is shown in brackets; the text is the only state marker (no colour-only state).
    private func refreshToggleTitles() {
        let states: [(NSButton, String, Bool)] = [
            (floatingWindowButton, "debug.console.float", view.window?.level == .mainMenu),
            (autoScrollButton, "debug.console.scroll", isAutoScrollEnabled),
            (clearButton, "debug.console.clear", false),
        ]
        for (button, key, isOn) in states {
            let title = key.localized.uppercased()
            LookStyle.setTitle(isOn ? "[\(title)]" : title, on: button)
        }
    }
    
    private func updateTextViewWithData(_ data: String) {
        lock.lock()
        defer {
            lock.unlock()
        }
        
        // split per line
        logsData.append(data)
        
        let shouldScroll = isAutoScrollEnabled && textView.visibleRect.maxY == textView.bounds.maxY
        let stringValue: String
        if !filterQuery.isEmpty {
            let filtered = logsData.filter({ $0.lowercased().contains(filterQuery.lowercased()) })
            filterTextField.setNumberOfOccurrencies(filtered.count)
            stringValue = filtered.joined()
        } else {
            filterTextField.setNumberOfOccurrencies(0)
            stringValue = logsData.joined()
        }
        textView.string = stringValue
        if shouldScroll {
            textView.scrollToEndOfDocument(self)
        }
    }
    
    private func startListeningForConsoleEvents() {
        Roger.listenForSTDOUTEvents { [weak self] incomingLogs in
            self?.updateTextViewWithData(incomingLogs)
        }
        Roger.listenForSTDERREvents { [weak self] incomingLogs in
            self?.updateTextViewWithData(incomingLogs)
        }
    }
    
    // MARK: IB Actions
    
    @IBAction private func didSelectAction(_ sender: Any?) {
        guard let control = sender as? NSControl else {
            return
        }
        switch control {
        case floatingWindowButton:
            isFloatingWindow = !isFloatingWindow
        
        case filterTextField.textField:
            filterQuery = filterTextField.textField.stringValue
            
        case filterTextField.clearButton:
            filterTextField.textField.stringValue = ""
            filterQuery = ""
            view.window?.makeFirstResponder(nil)
            
        case autoScrollButton:
            isAutoScrollEnabled = !isAutoScrollEnabled
        
        case clearButton:
            logsData.removeAll()
            updateTextViewWithData("")
            
        default:
            return
        }
    }
    
    // MARK: Actions moved here from the Debug... submenu
    
    @objc private func reloadWidgets() {
        AppController.shared.reloadWidgets {}
    }
    
    @objc private func toggleTouchBarVisibility() {
        AppController.shared.toggleVisibility()
    }
    
    @objc private func relaunch() {
        AppController.shared.relaunch()
    }
    
}
