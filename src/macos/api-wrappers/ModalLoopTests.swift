import XCTest

final class ModalLoopTests: XCTestCase {
    /// The main queue is where the switcher's display timer and key releases arrive, so an alert must not hold it.
    func testTheMainQueueRunsDuringALoopStartedOutsideIt() {
        let loopEnded = expectation(description: "the nested loop ended")
        var ranDuringLoop = false
        DispatchQueue.main.async {
            RunLoop.performOutsideMainQueue {
                DispatchQueue.main.async {
                    ranDuringLoop = true
                    CFRunLoopStop(CFRunLoopGetMain())
                }
                CFRunLoopRunInMode(.defaultMode, 1, false)
                XCTAssertTrue(ranDuringLoop)
                loopEnded.fulfill()
            }
        }
        wait(for: [loopEnded], timeout: 5)
    }
}
