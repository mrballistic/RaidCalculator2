//
//  QNAP.swift
//  RaidCalculator2
//
//  QNAP has no hybrid RAID: “If disks with different capacities are combined
//  in one RAID group with disk failure tolerance, all disks function according
//  to the capacity of the smallest disk” (the “RAID types” pages of QTS 5.2 and
//  QuTS hero h5.2). So one RAID group of the installed drives, every drive
//  counted as the smallest, and plain parity arithmetic. QuTS hero gets no
//  RAID-Z padding estimate: QNAP does not document that its RAID 5, 6 and TP
//  are RAID-Z underneath. Same rules and figures as nascalculator.com
//  (RaidCalculator-web/src/core/nas/qnap.ts).
//

import Foundation

/// QNAP's two operating systems: QTS, and the ZFS-based QuTS hero.
enum QNAPOS: String, CaseIterable, Identifiable, Codable {
    case qts
    case hero

    var id: String { rawValue }

    /// Product names stay untranslated in every language.
    var displayName: String {
        switch self {
        case .qts: "QTS"
        case .hero: "QuTS hero"
        }
    }
}

/// The RAID types offered for QNAP, with the drive counts from QNAP's “RAID
/// types” pages. RAID 0, JBOD and Single are deliberately not offered: QNAP's
/// smallest-disk rule is stated only for groups with disk failure tolerance,
/// so what those do with mixed sizes is unverified.
enum QNAPRaidType: String, CaseIterable, Identifiable, Codable {
    case raid1
    case raid5
    case raid6
    case raid10
    case raid50
    case raid60
    /// QuTS hero only.
    case triple
    /// QuTS hero only.
    case raidtp

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .raid1: "RAID 1"
        case .raid5: "RAID 5"
        case .raid6: "RAID 6"
        case .raid10: "RAID 10"
        case .raid50: "RAID 50"
        case .raid60: "RAID 60"
        case .triple: "Triple Mirror"
        case .raidtp: "RAID-TP"
        }
    }

    /// The most drives QNAP puts in one RAID group, or in one subgroup of RAID 50 or 60.
    private static let groupMax = 16

    /// The drives one RAID group of this type may hold.
    ///
    /// RAID-TP: the QuTS hero page says 5 to 24 disks, but QNAP's own RAID
    /// selector allows 16 disks a group for every type. The smaller limit is used.
    var drives: ClosedRange<Int> {
        switch self {
        case .raid1: 2...2
        case .raid5: 3...Self.groupMax
        case .raid6, .raid10: 4...Self.groupMax
        case .raid50: 6...30
        case .raid60: 8...30
        case .triple: 3...3
        case .raidtp: 5...Self.groupMax
        }
    }

    /// Drives' worth of redundancy; in each subgroup for RAID 50 and 60.
    var parity: Int {
        switch self {
        case .raid1, .raid5, .raid10, .raid50: 1
        case .raid6, .raid60, .triple: 2
        case .raidtp: 3
        }
    }

    var heroOnly: Bool { self == .triple || self == .raidtp }

    /// The drives one subgroup may hold, for RAID 50 and 60; nil for types without subgroups.
    var width: ClosedRange<Int>? {
        switch self {
        case .raid50: 3...Self.groupMax
        case .raid60: 4...Self.groupMax
        case .raid1, .raid5, .raid6, .raid10, .triple, .raidtp: nil
        }
    }

    /// The types an operating system offers, in menu order: QuTS hero adds Triple Mirror and RAID-TP.
    static func types(for os: QNAPOS) -> [QNAPRaidType] {
        allCases.filter { os == .hero || !$0.heroOnly }
    }
}

struct QNAPCalculator {
    /// The subgroups a RAID 50 or RAID 60 group may be split into.
    static let groupsRange = 2...10

    /// Why a RAID group of `drives` drives can't be built as `type` in `groups` subgroups, if it can't.
    func warning(drives: Int, type: QNAPRaidType, groups: Int) -> String? {
        let range = type.drives
        if drives == 0 { return "no_drives".localized() }
        if range.lowerBound == range.upperBound {
            return drives == range.lowerBound ? nil : String(format: "qnap_exact_drives".localized(), type.displayName, range.lowerBound)
        }
        if drives < range.lowerBound { return String(format: "qnap_too_few".localized(), type.displayName, range.lowerBound) }
        if drives > range.upperBound { return String(format: "qnap_too_many".localized(), type.displayName, range.upperBound) }
        if type == .raid10, drives % 2 != 0 { return "qnap_odd_drives".localized() }
        if let width = type.width {
            guard groups > 0, drives % groups == 0 else { return String(format: "groups_uneven".localized(), drives, groups) }
            let each = drives / groups
            if each < width.lowerBound { return String(format: "group_too_narrow".localized(), type.displayName, width.lowerBound) }
            if each > width.upperBound { return String(format: "qnap_group_too_wide".localized(), type.displayName, width.upperBound) }
        }
        return nil
    }

    /// The subgroup counts that split `drives` drives into equal subgroups of a width `type` allows.
    func groupCounts(drives: Int, type: QNAPRaidType) -> [Int] {
        Self.groupsRange.filter { warning(drives: drives, type: type, groups: $0) == nil }
    }

    /// What the drive at `position` (of `drives`, in bay order) is drawn as.
    /// QNAP spreads parity across a group; it is drawn on the last drives to
    /// keep the picture readable. A mirror's first drive is data and the rest
    /// copies; RAID 10 pairs drives in bay order; RAID 50 and 60 fill their
    /// subgroups in bay order, each with its own parity on its last drives.
    private func role(_ type: QNAPRaidType, position: Int, drives: Int, groups: Int) -> SegmentRole {
        switch type {
        case .raid1, .triple:
            return position == 0 ? .data : .mirror
        case .raid10:
            return position % 2 == 0 ? .data : .mirror
        case .raid5, .raid6, .raidtp:
            return position >= drives - type.parity ? .parity : .data
        case .raid50, .raid60:
            let width = drives / groups
            return position % width >= width - type.parity ? .parity : .data
        }
    }

    /// One RAID group of the installed drives. Every drive counts as the
    /// smallest; the rest of each larger drive is unused. An invalid group
    /// makes nothing usable and is drawn wholly unused.
    func calculate(bays: [Double?], type: QNAPRaidType, groups: Int) -> BayResult {
        let sizes = bays.compactMap { $0 }
        let warning = warning(drives: sizes.count, type: type, groups: groups)
        let valid = warning == nil
        let smallest = sizes.min() ?? 0
        var position = 0
        let segments: [[BaySegment]?] = bays.map { size in
            guard let size else { return nil }
            guard valid else { return [BaySegment(role: .unused, size: size)] }
            let role = role(type, position: position, drives: sizes.count, groups: groups)
            position += 1
            return [BaySegment(role: role, size: smallest), BaySegment(role: .unused, size: size - smallest)]
        }
        func total(_ role: SegmentRole) -> Double {
            segments.reduce(0) { sum, bay in
                sum + (bay ?? []).filter { $0.role == role }.reduce(0) { $0 + $1.size }
            }
        }
        // Mirrors promise one failure a pair (RAID 10) or all but one copy; the
        // rest their parity, of which a RAID 50 or 60 group is sure of only one subgroup's.
        return BayResult(
            usableCapacity: valid ? total(.data) : 0,
            rawCapacity: sizes.reduce(0, +),
            unusedCapacity: valid ? total(.unused) : 0,
            failuresTolerated: valid ? type.parity : 0,
            warningMessage: warning,
            bays: segments.withoutEmptySlices
        )
    }

    /// The one drive that adds the most space: a drive as large as the
    /// smallest in the first empty bay (a larger one would add no more), or the
    /// next size up in place of the smallest drive when it alone holds every
    /// other drive back. The larger gain wins, and a tie goes to the empty bay,
    /// which retires no drive. Nothing when neither adds space (RAID 1 is full
    /// at two drives).
    func suggestion(bays: [Double?], type: QNAPRaidType, groups: Int) -> BaySuggestion? {
        let current = calculate(bays: bays, type: type, groups: groups)
        guard current.warningMessage == nil else { return nil }
        let sizes = bays.compactMap { $0 }
        guard let smallest = sizes.min() else { return nil }
        func gain(bay: Int, size: Double) -> Double {
            var upgraded = bays
            upgraded[bay] = size
            return calculate(bays: upgraded, type: type, groups: groups).usableCapacity - current.usableCapacity
        }
        var candidates: [BaySuggestion] = []
        if let empty = bays.firstIndex(where: { $0 == nil }) {
            candidates.append(BaySuggestion(kind: .add(bay: empty), size: smallest, gain: gain(bay: empty, size: smallest)))
        }
        let larger = sizes.filter { $0 > smallest }
        if let next = larger.min(), larger.count == sizes.count - 1, let bay = bays.firstIndex(where: { $0 == smallest }) {
            candidates.append(BaySuggestion(kind: .replace(bay: bay, currentSize: smallest), size: next, gain: gain(bay: bay, size: next)))
        }
        var best: BaySuggestion?
        for candidate in candidates where candidate.gain > (best?.gain ?? 0) { best = candidate }
        return best
    }
}
