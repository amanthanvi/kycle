import XCTest

final class ShowSwitchTests: XCTestCase {
    func testTurningShowOffStoresWhatTurningHideOnStored() {
        XCTAssertEqual(ShowSwitch.storedValue(isOn: false), "true")
    }

    func testTurningShowOnStoresWhatTurningHideOffStored() {
        XCTAssertEqual(ShowSwitch.storedValue(isOn: true), "false")
    }

    /// Values saved by the "Hide …" switches, or by older versions, are read the way the app reads them
    /// (`Bool(String)`), and the "Show …" switch displays the opposite.
    func testExistingStoredValuesDisplayAsTheirOpposite() {
        XCTAssertEqual(Bool("true").map(ShowSwitch.isOn(storedHide:)), false)
        XCTAssertEqual(Bool("false").map(ShowSwitch.isOn(storedHide:)), true)
    }
}
