import XCTest
@testable import TouchbarCustomizations

/// Stands in for the real login-item service: tests must never register a login item.
private final class FakeLoginItem: LoginItem {
    var status: LoginItemStatus
    var error: Error?
    private(set) var setEnabledCalls: [Bool] = []
    private(set) var openSettingsCalls = 0

    init(status: LoginItemStatus = .disabled, error: Error? = nil) {
        self.status = status
        self.error = error
    }

    func setEnabled(_ on: Bool) throws {
        setEnabledCalls.append(on)
        if let error = error { throw error }
        status = on ? .enabled : .disabled
    }

    func openSettings() { openSettingsCalls += 1 }
}

private struct FakeFailure: Error {}

final class LoginItemTests: XCTestCase {

    override func setUp() {
        super.setUp()
        _ = makeIsolatedDefaults(for: self)
    }

    override func tearDown() {
        Preferences.loginItem = MainAppLoginItem()
        super.tearDown()
    }

    private func makePreferencesController() -> PreferencesViewController {
        let controller = PreferencesViewController()
        _ = controller.view // builds the view and runs viewDidLoad
        return controller
    }

    func testEnableCallsRegister() {
        let fake = FakeLoginItem()
        Preferences.loginItem = fake
        Preferences[.launchAtLogin] = true
        XCTAssertEqual(fake.setEnabledCalls, [true])
        XCTAssertEqual(Preferences[.launchAtLogin] as Bool, true)
    }

    func testDisableCallsUnregister() {
        let fake = FakeLoginItem(status: .enabled)
        Preferences.loginItem = fake
        Preferences[.launchAtLogin] = false
        XCTAssertEqual(fake.setEnabledCalls, [false])
        XCTAssertEqual(Preferences[.launchAtLogin] as Bool, false)
    }

    func testRequiresApprovalShowsNote() {
        Preferences.loginItem = FakeLoginItem(status: .requiresApproval)
        let controller = makePreferencesController()
        XCTAssertEqual(controller.launchAtLoginCheckbox.state, .on)
        XCTAssertFalse(controller.launchAtLoginNoteButton.isHidden)
        // The note is really installed, next to the checkbox, which is still in the hierarchy.
        XCTAssertNotNil(controller.launchAtLoginNoteButton.superview)
        XCTAssertNotNil(controller.launchAtLoginCheckbox.superview)
        XCTAssertTrue(controller.launchAtLoginCheckbox.isDescendant(of: controller.view))
        XCTAssertTrue(controller.launchAtLoginNoteButton.isDescendant(of: controller.view))
    }

    func testEnabledHidesNote() {
        Preferences.loginItem = FakeLoginItem(status: .enabled)
        let controller = makePreferencesController()
        XCTAssertEqual(controller.launchAtLoginCheckbox.state, .on)
        XCTAssertTrue(controller.launchAtLoginNoteButton.isHidden)
    }

    func testErrorLeavesCheckboxOff() {
        let fake = FakeLoginItem(error: FakeFailure())
        Preferences.loginItem = fake
        let controller = makePreferencesController()
        controller.launchAtLoginCheckbox.performClick(nil) // asks for "on"
        XCTAssertEqual(fake.setEnabledCalls, [true])
        XCTAssertEqual(controller.launchAtLoginCheckbox.state, .off)
        XCTAssertTrue(controller.launchAtLoginNoteButton.isHidden)
        // The failure is said under the checkbox, in Silkscreen, not only logged.
        XCTAssertFalse(controller.launchAtLoginErrorLabel.isHidden)
        XCTAssertTrue(controller.launchAtLoginErrorLabel.isDescendant(of: controller.view))
        XCTAssertEqual(controller.launchAtLoginErrorLabel.font?.familyName, "Silkscreen")
        XCTAssertFalse(controller.launchAtLoginErrorLabel.stringValue.isEmpty)
    }

    func testFailedUnregisterShowsNote() {
        let fake = FakeLoginItem(status: .enabled, error: FakeFailure())
        Preferences.loginItem = fake
        let controller = makePreferencesController()
        controller.launchAtLoginCheckbox.performClick(nil) // asks for "off"
        XCTAssertEqual(fake.setEnabledCalls, [false])
        XCTAssertEqual(controller.launchAtLoginCheckbox.state, .on)
        XCTAssertFalse(controller.launchAtLoginErrorLabel.isHidden)
    }

    func testSuccessHidesFailureNote() {
        let fake = FakeLoginItem()
        Preferences.loginItem = fake
        let controller = makePreferencesController()
        XCTAssertTrue(controller.launchAtLoginErrorLabel.isHidden)
        controller.launchAtLoginCheckbox.performClick(nil)
        XCTAssertTrue(controller.launchAtLoginErrorLabel.isHidden)
    }

    func testApprovalNoteIsAnAccessibleButton() {
        let fake = FakeLoginItem(status: .requiresApproval)
        Preferences.loginItem = fake
        let controller = makePreferencesController()
        let note = controller.launchAtLoginNoteButton
        XCTAssertFalse(note.isBordered)
        // A stock NSButton is exposed to VoiceOver through its cell.
        XCTAssertEqual(note.cell?.accessibilityRole(), .button)
        XCTAssertFalse(note.accessibilityLabel()?.isEmpty ?? true)
        note.performClick(nil)
        XCTAssertEqual(fake.openSettingsCalls, 1)
    }

    func testClickingCheckboxEnables() {
        let fake = FakeLoginItem()
        Preferences.loginItem = fake
        let controller = makePreferencesController()
        controller.launchAtLoginCheckbox.performClick(nil)
        XCTAssertEqual(fake.setEnabledCalls, [true])
        XCTAssertEqual(controller.launchAtLoginCheckbox.state, .on)
    }
}
