import XCTest

final class ShowSwitchTests: XCTestCase {
    /// What the "Hide …" switch wrote: "true" when the switch was on.
    private func hideSwitchStoredValue(hideSwitchOn: Bool) -> String {
        String(hideSwitchOn)
    }

    func testTurningShowOffStoresWhatTurningHideOnStored() {
        XCTAssertEqual(ShowSwitch.storedValue(isOn: false), hideSwitchStoredValue(hideSwitchOn: true))
        XCTAssertEqual(ShowSwitch.storedValue(isOn: false), "true")
    }

    func testTurningShowOnStoresWhatTurningHideOffStored() {
        XCTAssertEqual(ShowSwitch.storedValue(isOn: true), hideSwitchStoredValue(hideSwitchOn: false))
        XCTAssertEqual(ShowSwitch.storedValue(isOn: true), "false")
    }

    /// Values saved by the "Hide …" switches, or by older versions, are read the way the app reads them
    /// (`Bool(String)`), and the "Show …" switch displays the opposite.
    func testExistingStoredValuesDisplayAsTheirOpposite() {
        XCTAssertEqual(Bool("true").map(ShowSwitch.isOn(storedHide:)), false)
        XCTAssertEqual(Bool("false").map(ShowSwitch.isOn(storedHide:)), true)
    }

    func testRoundTripKeepsTheStoredValue() {
        for stored in ["true", "false"] {
            let isOn = ShowSwitch.isOn(storedHide: Bool(stored)!)
            XCTAssertEqual(ShowSwitch.storedValue(isOn: isOn), stored)
        }
    }

    func testKeysKeepTheirHideNames() {
        XCTAssertEqual(ShowSwitch.hidePreferenceKeys, ["hideStatusIcons", "hideSpaceNumberLabels", "hideColoredCircles"])
    }
}
