//
//  QNAPCalculatorTests.swift
//  RaidCalculator2Tests
//
//  The rule and the drive counts are QNAP's own (“RAID types”, QTS 5.2 and
//  QuTS hero h5.2): in a RAID group with disk failure tolerance every disk
//  works at the capacity of the smallest. Same cases as the site's
//  tests/core/qnap.test.ts, so the two can't drift apart unnoticed.
//

import Foundation
import Testing
@testable import RAID_Calc

struct QNAPCalculatorTests {

    let calculator = QNAPCalculator()

    private func drives(_ count: Int, size: Double = 8) -> [Double?] { Array(repeating: size, count: count) }

    /// Each installed bay's first slice: the role it is drawn as.
    private func roles(_ result: BayResult) -> [SegmentRole?] { result.bays.map { $0?.first?.role } }

    private func figures(_ result: BayResult) -> [Double] {
        [result.usableCapacity, result.unusedCapacity, Double(result.failuresTolerated)]
    }

    private func calculate(_ bays: [Double?], _ type: QNAPRaidType, groups: Int = 2) -> BayResult {
        calculator.calculate(bays: bays, type: type, groups: groups)
    }

    // MARK: The types

    @Test func qtsOffersSixAndQuTSHeroAddsTwo() {
        #expect(QNAPRaidType.types(for: .qts) == [.raid1, .raid5, .raid6, .raid10, .raid50, .raid60])
        #expect(QNAPRaidType.types(for: .hero) == [.raid1, .raid5, .raid6, .raid10, .raid50, .raid60, .triple, .raidtp])
        #expect(QNAPRaidType.allCases.map(\.displayName) == ["RAID 1", "RAID 5", "RAID 6", "RAID 10", "RAID 50", "RAID 60", "Triple Mirror", "RAID-TP"])
        #expect(QNAPOS.allCases.map(\.displayName) == ["QTS", "QuTS hero"])
    }

    // RAID 0, JBOD and Single are left out on purpose: QNAP's smallest-disk
    // rule covers only groups with disk failure tolerance.
    @Test func noneWithoutRedundancyIsOffered() {
        #expect(QNAPRaidType.allCases.allSatisfy { $0.parity >= 1 })
    }

    @Test func driveCountsAreQNAPsWithSixteenAGroupForRAIDTP() {
        // QNAP's page says 5 to 24 for RAID-TP; its RAID selector allows 16 a group. The smaller is used.
        #expect(QNAPRaidType.allCases.map(\.drives) == [2...2, 3...16, 4...16, 4...16, 6...30, 8...30, 3...3, 5...16])
        #expect(QNAPRaidType.raid50.width == 3...16)
        #expect(QNAPRaidType.raid60.width == 4...16)
        #expect(QNAPCalculator.groupsRange == 2...10)
    }

    // MARK: Every drive counts as the smallest

    @Test func raid1OnTwoDrivesKeepsOneDrivesWorth() {
        let r = calculate([4, 8], .raid1)
        #expect(figures(r) == [4, 4, 1])
        #expect(r.bays == [
            [BaySegment(role: .data, size: 4)],
            [BaySegment(role: .mirror, size: 4), BaySegment(role: .unused, size: 4)],
        ])
    }

    @Test func raid5OnMixedDrives() {
        let r = calculate([4, 4, 8, 8], .raid5)
        #expect(figures(r) == [12, 8, 1])
        #expect(r.rawCapacity == 24)
        #expect(r.efficiency == 0.5)
        #expect(r.warningMessage == nil)
        #expect(roles(r) == [.data, .data, .data, .parity])
    }

    @Test func raid5DrawsParityOnTheLastDrive() {
        let r = calculate([4, 8, 8, 16], .raid5)
        #expect(figures(r) == [12, 20, 1])
        #expect(r.rawCapacity == 36)
        #expect(r.bays[3] == [BaySegment(role: .parity, size: 4), BaySegment(role: .unused, size: 12)])
        // No zero-size slice on the smallest drive.
        #expect(r.bays[0] == [BaySegment(role: .data, size: 4)])
    }

    @Test func raid6AndRaid10OnMixedDrives() {
        let six = calculate([4, 8, 8, 16], .raid6)
        #expect(figures(six) == [8, 20, 2])
        #expect(roles(six) == [.data, .data, .parity, .parity])
        // RAID 10 pairs drives in bay order and promises one failure.
        let ten = calculate([4, 8, 8, 16], .raid10)
        #expect(figures(ten) == [8, 20, 1])
        #expect(roles(ten) == [.data, .mirror, .data, .mirror])
    }

    @Test func raid50KeepsOneDriveOfParityInEachSubgroup() {
        let r = calculate([4, 8, 8, 16, 16, 16], .raid50)
        #expect(figures(r) == [16, 44, 1])
        #expect(r.rawCapacity == 68)
        #expect(roles(r) == [.data, .data, .parity, .data, .data, .parity])
        // Nine drives in three subgroups: (9 − 3) × 8.
        let three = calculate(drives(9), .raid50, groups: 3)
        #expect(figures(three) == [48, 0, 1])
        #expect(roles(three) == [.data, .data, .parity, .data, .data, .parity, .data, .data, .parity])
    }

    @Test func raid60KeepsTwoDrivesOfParityInEachSubgroup() {
        let r = calculate([4, 8, 8, 16, 8, 8, 8, 8], .raid60)
        #expect(figures(r) == [16, 36, 2])
        #expect(roles(r) == [.data, .data, .parity, .parity, .data, .data, .parity, .parity])
    }

    @Test func tripleMirrorAndRAIDTP() {
        let triple = calculate([4, 8, 16], .triple)
        #expect(figures(triple) == [4, 16, 2])
        #expect(roles(triple) == [.data, .mirror, .mirror])
        let tp = calculate([4, 8, 8, 16, 16], .raidtp)
        #expect(figures(tp) == [8, 32, 3])
        #expect(roles(tp) == [.data, .data, .parity, .parity, .parity])
    }

    @Test func emptyBaysAreSkipped() {
        let r = calculate([4, nil, 8, 8, nil], .raid5)
        #expect(figures(r) == [8, 8, 1])
        #expect(roles(r) == [.data, nil, .data, .parity, nil])
        #expect(r.bays[1] == nil)
    }

    @Test func equalDrivesLeaveNothingUnused() {
        #expect(figures(calculate(drives(6), .raid6)) == [32, 0, 2])
        #expect(figures(calculate(drives(16), .raid5)) == [120, 0, 1])
        #expect(figures(calculate(drives(16), .raidtp)) == [104, 0, 3])
        #expect(figures(calculate(drives(30), .raid50)) == [224, 0, 1])
        #expect(figures(calculate(drives(30), .raid60, groups: 5)) == [160, 0, 2])
        #expect(figures(calculate(drives(16), .raid10)) == [64, 0, 1])
    }

    // QNAP does not document that QuTS hero's RAID 5, 6 and TP are RAID-Z
    // underneath, so there is no RAID-Z padding estimate.
    @Test(arguments: QNAPRaidType.allCases)
    func noTypeHasAZFSEstimate(type: QNAPRaidType) {
        let r = calculate(drives(type.drives.lowerBound), type)
        #expect(r.warningMessage == nil)
        #expect(r.zfsEstimate == nil)
    }

    // MARK: Invalid groups

    @Test func noDrives() {
        let r = calculate([nil, nil], .raid5)
        #expect(r.warningMessage == "no_drives".localized())
        #expect(r.rawCapacity == 0)
        #expect(r.bays == [nil, nil])
    }

    @Test func anInvalidGroupMakesNothingUsableAndIsDrawnUnused() {
        let r = calculate([4, 8, nil], .raid5)
        #expect(r.warningMessage == String(format: "qnap_too_few".localized(), "RAID 5", 3))
        #expect(figures(r) == [0, 0, 0])
        #expect(r.rawCapacity == 12)
        #expect(r.efficiency == 0)
        #expect(r.bays == [[BaySegment(role: .unused, size: 4)], [BaySegment(role: .unused, size: 8)], nil])
    }

    @Test(arguments: [(QNAPRaidType.raid5, 2, 3), (.raid6, 3, 4), (.raid10, 3, 4), (.raid50, 5, 6), (.raid60, 7, 8), (.raidtp, 4, 5)])
    func tooFewDrives(type: QNAPRaidType, count: Int, minimum: Int) {
        #expect(calculate(drives(count), type).warningMessage == String(format: "qnap_too_few".localized(), type.displayName, minimum))
    }

    @Test(arguments: [QNAPRaidType.raid5, .raid6, .raid10, .raidtp])
    func oneGroupStopsAtSixteenDrives(type: QNAPRaidType) {
        #expect(calculate(drives(16), type).warningMessage == nil)
        #expect(calculate(drives(18), type).warningMessage == String(format: "qnap_too_many".localized(), type.displayName, 16))
    }

    @Test func raid1TakesExactlyTwoAndTripleMirrorExactlyThree() {
        let two = String(format: "qnap_exact_drives".localized(), "RAID 1", 2)
        let three = String(format: "qnap_exact_drives".localized(), "Triple Mirror", 3)
        #expect(calculate(drives(1), .raid1).warningMessage == two)
        #expect(calculate(drives(2), .raid1).warningMessage == nil)
        #expect(calculate(drives(3), .raid1).warningMessage == two)
        #expect(calculate(drives(2), .triple).warningMessage == three)
        #expect(calculate(drives(3), .triple).warningMessage == nil)
        #expect(calculate(drives(4), .triple).warningMessage == three)
    }

    @Test func raid10NeedsAnEvenNumberOfDrives() {
        #expect(calculate(drives(5), .raid10).warningMessage == "qnap_odd_drives".localized())
        #expect(calculate(drives(15), .raid10).warningMessage == "qnap_odd_drives".localized())
        #expect(calculate(drives(6), .raid10).warningMessage == nil)
    }

    @Test func raid50And60NeedEqualSubgroups() {
        #expect(calculate(drives(7), .raid50).warningMessage == String(format: "groups_uneven".localized(), 7, 2))
        #expect(calculate(drives(10), .raid60, groups: 3).warningMessage == String(format: "groups_uneven".localized(), 10, 3))
    }

    // A subgroup is a RAID 5 or RAID 6 group of its own: 3 or 4 drives at least.
    @Test func subgroupsHaveAMinimumWidth() {
        #expect(calculate(drives(6), .raid50, groups: 3).warningMessage == String(format: "group_too_narrow".localized(), "RAID 50", 3))
        #expect(calculate(drives(9), .raid60, groups: 3).warningMessage == String(format: "group_too_narrow".localized(), "RAID 60", 4))
        #expect(calculate(drives(12), .raid60, groups: 3).warningMessage == nil)
    }

    // With two to ten subgroups and at most 30 bays a subgroup never passes
    // 15 drives, so the inputs can't reach this; the rule is checked all the same.
    @Test func subgroupsHaveAMaximumWidth() {
        #expect(calculator.warning(drives: 17, type: .raid50, groups: 1) == String(format: "qnap_group_too_wide".localized(), "RAID 50", 16))
        #expect(calculator.warning(drives: 16, type: .raid50, groups: 1) == nil)
        #expect(calculator.warning(drives: 30, type: .raid50, groups: 2) == nil)
    }

    @Test func subgroupCountsThatDivideTheDrives() {
        #expect(calculator.groupCounts(drives: 18, type: .raid50) == [2, 3, 6])
        #expect(calculator.groupCounts(drives: 18, type: .raid60) == [2, 3])
        #expect(calculator.groupCounts(drives: 30, type: .raid50) == [2, 3, 5, 6, 10])
        #expect(calculator.groupCounts(drives: 17, type: .raid50) == [])
        #expect(calculator.groupCounts(drives: 5, type: .raid50) == [])
    }

    // MARK: Suggestion

    @Test func nothingWhenNoOneDriveAddsSpace() {
        // Two drives hold the group at 4 TB, and no bay is empty.
        #expect(calculator.suggestion(bays: [4, 4, 8, 8], type: .raid5, groups: 2) == nil)
        #expect(calculator.suggestion(bays: drives(4), type: .raid6, groups: 2) == nil)
        // RAID 1 is full at two drives.
        #expect(calculator.suggestion(bays: [8, 8, nil], type: .raid1, groups: 2) == nil)
    }

    @Test func replacesTheOneDriveHoldingTheOthersBack() {
        #expect(calculator.suggestion(bays: [4, 8, 8, 8, 8], type: .raid5, groups: 2)
                == BaySuggestion(kind: .replace(bay: 0, currentSize: 4), size: 8, gain: 16))
    }

    @Test func addsADriveTheSizeOfTheSmallestToAnEmptyBay() {
        #expect(calculator.suggestion(bays: [8, 8, 8, nil], type: .raid5, groups: 2)
                == BaySuggestion(kind: .add(bay: 3), size: 8, gain: 8))
    }

    // MARK: In the NAS model

    @Test func settingsStoredBeforeQNAPStillDecode() throws {
        let old = #"{"synologyType":"SHR-2","unraidParity":2,"snapraidParity":3,"zfsParity":2}"#
        let settings = try JSONDecoder().decode(NASSettings.self, from: Data(old.utf8))
        #expect(settings.synologyType == .shr2)
        #expect(settings.unraidParity == 2)
        #expect(settings.snapraidParity == 3)
        #expect(settings.zfsParity == 2)
        #expect(settings.qnapOS == .qts)
        #expect(settings.qnapType == .raid5)
        #expect(settings.qnapGroups == 2)
    }

    @Test func switchingToQTSDropsAQuTSHeroOnlyType() {
        var settings = NASSettings()
        settings.setQNAPOS(.hero)
        settings.qnapType = .raidtp
        settings.setQNAPOS(.qts)
        #expect(settings.qnapType == .raid6)
        settings.qnapType = .raid10
        settings.setQNAPOS(.hero)
        #expect(settings.qnapType == .raid10)
    }

    @Test func theInfoSheetFollowsTheOperatingSystem() {
        #expect(InfoTopic.system(.qnap, qnapOS: .qts).keyPrefix == "qnap")
        #expect(InfoTopic.system(.qnap, qnapOS: .qts).title == "QNAP QTS")
        #expect(InfoTopic.system(.qnap, qnapOS: .hero).keyPrefix == "qnap_hero")
        #expect(InfoTopic.system(.qnap, qnapOS: .hero).title == "QNAP QuTS hero")
        #expect(InfoTopic.system(.synology, qnapOS: .hero).keyPrefix == "synology")
        for prefix in ["qnap", "qnap_hero"] {
            for field in ["description", "pros", "cons", "use_cases", "calculation"] {
                let key = "\(prefix)_\(field)"
                #expect(key.localized() != key, "missing \(key)")
            }
        }
    }

    @Test func aSavedQNAPSetupComparesItsOwnSettingsOnly() {
        var a = NASSetup(system: .qnap, bays: [8, 8, 8, 8], settings: NASSettings())
        var b = a
        b.settings.qnapGroups = 3   // RAID 5 has no subgroups
        b.settings.unraidParity = 2
        #expect(a.isEquivalent(to: b))
        b.settings.qnapType = .raid6
        #expect(!a.isEquivalent(to: b))
        a.settings.qnapType = .raid50
        b.settings.qnapType = .raid50
        #expect(!a.isEquivalent(to: b))
    }
}
