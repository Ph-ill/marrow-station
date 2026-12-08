import XCTest
@testable import MarrowSim

final class SliceTouchControlsTests: XCTestCase {
    func testThreeFingersHaveExclusiveOwnershipAndReleaseIndependently() {
        var controls = SliceTouchControls<Int>()
        XCTAssertTrue(controls.begin(1, in: .walk))
        XCTAssertTrue(controls.begin(2, in: .aim))
        XCTAssertTrue(controls.begin(3, in: .repair))
        XCTAssertFalse(controls.begin(1, in: .repair))
        XCTAssertFalse(controls.begin(4, in: .walk))
        XCTAssertFalse(controls.begin(4, in: .aim))
        XCTAssertFalse(controls.begin(4, in: .repair))
        XCTAssertFalse(controls.begin(4, in: .none))
        controls.end(99)
        controls.end(2)
        XCTAssertEqual(controls.walk, 1)
        XCTAssertNil(controls.aim)
        XCTAssertEqual(controls.repair, 3)
        XCTAssertTrue(controls.repairing)
        XCTAssertTrue(controls.begin(4, in: .aim))
        controls.end(3)
        XCTAssertFalse(controls.repairing)
        XCTAssertEqual(controls.aim, 4)
        controls.end(1)
        XCTAssertNil(controls.walk)
    }

    func testRepairDragOffCancelsProgressAndReentryNeedsFullHold() throws {
        var controls = SliceTouchControls<Int>()
        var sim = DarkSlice(content: try Repo.content())
        sim.sever(0)
        controls.begin(1, in: .repair)
        for _ in 0..<39 { sim.step(.init(repair: controls.repairing)) }
        XCTAssertTrue(sim.lamps[0].severed)
        controls.move(99, insideRepair: false)
        XCTAssertTrue(controls.repairing, "An unrelated finger cannot stop REPAIR")
        controls.move(1, insideRepair: false)
        XCTAssertFalse(controls.repairing)
        sim.step(.init(repair: controls.repairing))
        XCTAssertTrue(sim.lamps[0].severed)
        controls.move(1, insideRepair: true)
        for _ in 0..<39 { sim.step(.init(repair: controls.repairing)) }
        XCTAssertTrue(sim.lamps[0].severed, "Leaving the button cancels accumulated repair time")
        sim.step(.init(repair: controls.repairing))
        XCTAssertFalse(sim.lamps[0].severed)
        controls.end(1)
        controls.move(1, insideRepair: true)
        XCTAssertFalse(controls.repairing, "A cancelled or ended touch cannot reactivate repair")
    }

    func testDownWakeAndRestartDiscardOldTouchesAndAcceptNewOnes() {
        var controls = SliceTouchControls<Int>()
        for transition in 0..<3 { // Down/wake, loss/restart, survival/restart
            let base = transition * 10
            XCTAssertTrue(controls.begin(base + 1, in: .walk))
            XCTAssertTrue(controls.begin(base + 2, in: .aim))
            XCTAssertTrue(controls.begin(base + 3, in: .repair))
            XCTAssertTrue(controls.setEnabled(false))
            XCTAssertNil(controls.walk)
            XCTAssertNil(controls.aim)
            XCTAssertNil(controls.repair)
            XCTAssertFalse(controls.repairing)
            XCTAssertFalse(controls.begin(base + 4, in: .walk))
            XCTAssertFalse(controls.begin(base + 5, in: .aim))
            XCTAssertFalse(controls.begin(base + 6, in: .repair))
            XCTAssertTrue(controls.setEnabled(true))
            controls.move(base + 3, insideRepair: true)
            XCTAssertFalse(controls.repairing)
            XCTAssertTrue(controls.begin(base + 7, in: .walk))
            XCTAssertTrue(controls.begin(base + 8, in: .aim))
            XCTAssertTrue(controls.begin(base + 9, in: .repair))
            // Late ends/cancellations from fingers held over the overlay cannot release new ones.
            for id in (base + 1)...(base + 6) { controls.end(id) }
            XCTAssertEqual(controls.walk, base + 7)
            XCTAssertEqual(controls.aim, base + 8)
            XCTAssertEqual(controls.repair, base + 9)
            XCTAssertTrue(controls.repairing)
            controls.reset()
        }
    }
}
