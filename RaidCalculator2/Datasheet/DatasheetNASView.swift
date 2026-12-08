//
//  DatasheetNASView.swift
//  RaidCalculator2
//
//  SPIKE (throwaway): the NAS tab in the site's Datasheet look, on a system
//  Form with system controls. Same view model, strings and identifiers as NASView.
//  Not done here: iPad two columns, the comparison sheet's own styling, the
//  custom-size alert, large-text layouts.
//

import SwiftUI

struct DatasheetNASView: View {
    @State private var viewModel = NASViewModel()
    @State private var customSizeBay: Int?
    @State private var customSizeText = ""
    @State private var showingInfo = false
    @State private var showingComparison = false
    @State private var pendingSystem: NASSystem?
    @State private var confirmingRevert = false
    @State private var figureVisible = true
    @State private var twoColumns = false
    @State private var notesRequest = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motion: Animation? { reduceMotion ? nil : .snappy }

    private var parsedCustomSize: Double? {
        guard let value = try? FloatingPointFormatStyle<Double>.number.parseStrategy.parse(customSizeText), value > 0 else { return nil }
        return value
    }

    var body: some View {
        ScrollViewReader { proxy in
            form.dsScrollsToEndForScreenshots(proxy)
                .onChange(of: notesRequest) {
                    withAnimation(motion) { proxy.scrollTo("dsNotes", anchor: .top) }
                }
        }
        // Spike aid: SPIKE_SHOW=info (or compare, on NAS) opens that sheet at launch.
        .task {
            let show = ProcessInfo.processInfo.environment["SPIKE_SHOW"]
            if show == "info" || show == "about" { if twoColumns { notesRequest += 1 } else { showingInfo = true } }
            if show == "compare" { showingComparison = true }
        }
    }

    private var form: some View {
        DSColumns(twoColumns: $twoColumns) {
            answer
            if twoColumns {
                Section {
                    DSCornerGuard()
                    DatasheetComparisonColumns(comparison: viewModel.comparison, current: viewModel.system) { system in
                        withAnimation(motion) { viewModel.system = system }
                    }
                    .dsFormRow(separator: false)
                    DSCornerGuard()
                } header: {
                    DSFormHeader(title: "compare_header".localized())
                }
            }
            suggestion
        } inputs: {
            setup
            currentSetup
            drives
        } extras: {
        } notes: {
            DatasheetInfoBand(topic: .system(viewModel.system, qnapOS: viewModel.settings.qnapOS))
        }
        .navigationTitle(viewModel.system.displayName)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if twoColumns { notesRequest += 1 } else { showingInfo = true }
                } label: {
                    Label(String(format: "about_level".localized(), viewModel.system.displayName), systemImage: "info")
                }
                .accessibilityIdentifier("nasInfo")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !figureVisible, viewModel.result.warningMessage == nil {
                DSResultBar(value: NASView.tb(viewModel.result.usableCapacity))
            }
        }
        .sensoryFeedback(.selection, trigger: viewModel.system)
        .sensoryFeedback(.selection, trigger: viewModel.bayCount)
        .sheet(isPresented: $showingInfo) { DatasheetInfoSheet(topic: .system(viewModel.system, qnapOS: viewModel.settings.qnapOS)) }
        .sheet(isPresented: $showingComparison, onDismiss: {
            if let system = pendingSystem {
                pendingSystem = nil
                withAnimation(motion) { viewModel.system = system }
            }
        }) {
            DatasheetComparisonSheet(comparison: viewModel.comparison, current: viewModel.system) { pendingSystem = $0 }
        }
        .alert(
            "custom_size".localized(),
            isPresented: Binding(get: { customSizeBay != nil }, set: { if !$0 { customSizeBay = nil } })
        ) {
            TextField(String("TB"), text: $customSizeText)
                .keyboardType(.decimalPad)
            Button("cancel".localized(), role: .cancel) {}
            Button("done".localized()) {
                if let bay = customSizeBay, let size = parsedCustomSize {
                    withAnimation(motion) { viewModel.setSize(size, forBay: bay) }
                }
            }
            .disabled(parsedCustomSize == nil)
        }
    }

    /// “RAID 5: every drive counts as 4 TB.”, under the figure for QNAP with mixed sizes.
    private var smallestNote: String? {
        let sizes = viewModel.bays.compactMap { $0 }
        guard viewModel.system == .qnap, viewModel.result.warningMessage == nil,
              let smallest = sizes.min(), sizes.contains(where: { $0 > smallest }) else { return nil }
        return String(format: "qnap_smallest_note".localized(), viewModel.settings.qnapType.displayName, NASView.tb(smallest))
    }

    // MARK: Answer

    private var answer: some View {
        Section {
            DSCornerGuard()
            DatasheetResults(result: viewModel.result, system: viewModel.system, note: smallestNote, figureVisible: $figureVisible)
                .dsFormRow(separator: false)

            if let warning = viewModel.result.warningMessage {
                DSNotice(kind: .error, text: warning)
                    .dsFormRow(separator: false)
            }

            ForEach(viewModel.hints, id: \.self) { hint in
                DSNotice(kind: .advice, text: NASView.text(for: hint), textIdentifier: "nasHint") {
                    if case .snapraidParity(let recommended, _) = hint {
                        Button(String(format: "use_parity_count".localized(), recommended)) {
                            withAnimation(motion) { viewModel.settings.setParity(recommended, for: .snapraid) }
                        }
                        .buttonStyle(.glass)
                        .foregroundStyle(DS.accent)
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("applyParityHint")
                    }
                }
                .dsFormRow(separator: false)
            }

            if !twoColumns {
                Button("compare_systems".localized()) { showingComparison = true }
                    .accessibilityIdentifier("compareSystems")
                    .dsActionRow()
            }
        }
    }

    // MARK: Setup

    private var setup: some View {
        Section {
            DSMenuRow(title: "nas_system".localized(), value: viewModel.system.displayName, selection: Binding(
                get: { viewModel.system },
                set: { value in withAnimation(motion) { viewModel.system = value } }
            )) {
                ForEach(NASSystem.allCases) { Text($0.displayName).tag($0) }
            }
            .accessibilityIdentifier("nasSystem")
            .dsFormRow()

            CountStepper(
                title: "bay_count".localized(),
                value: Binding(get: { viewModel.bayCount }, set: { value in withAnimation(motion) { viewModel.setBayCount(value) } }),
                range: viewModel.system.bayRange,
                identifier: "bayCount"
            )
            .dsFormRow()

            switch viewModel.system {
            case .synology:
                DSMenuRow(title: "raid_type".localized(), value: viewModel.settings.synologyType.rawValue, selection: Binding(
                    get: { viewModel.settings.synologyType },
                    set: { value in withAnimation(motion) { viewModel.settings.synologyType = value } }
                )) {
                    ForEach(SynologyRaidType.allCases) { Text($0.rawValue).tag($0) }
                }
                .dsFormRow()
            case .unraid, .snapraid:
                CountStepper(
                    title: "parity_drives".localized(),
                    value: Binding(
                        get: { viewModel.settings.parity(for: viewModel.system) ?? 1 },
                        set: { value in withAnimation(motion) { viewModel.settings.setParity(value, for: viewModel.system) } }
                    ),
                    range: viewModel.system.parityRange ?? 1...1,
                    identifier: "parityCount"
                )
                .dsFormRow()
            case .zfs:
                DSMenuRow(title: "nas_zfs_level".localized(), value: ZFSMixedCalculator.level(parity: viewModel.settings.zfsParity).displayName, selection: Binding(
                    get: { viewModel.settings.zfsParity },
                    set: { value in withAnimation(motion) { viewModel.settings.setParity(value, for: .zfs) } }
                )) {
                    ForEach(1...3, id: \.self) { Text(ZFSMixedCalculator.level(parity: $0).displayName).tag($0) }
                }
                .accessibilityIdentifier("zfsLevel")
                .dsFormRow()
            case .qnap:
                DSMenuRow(title: "qnap_os".localized(), value: viewModel.settings.qnapOS.displayName, selection: Binding(
                    get: { viewModel.settings.qnapOS },
                    set: { value in withAnimation(motion) { viewModel.settings.setQNAPOS(value) } }
                )) {
                    ForEach(QNAPOS.allCases) { Text($0.displayName).tag($0) }
                }
                .accessibilityIdentifier("qnapOS")
                .dsFormRow()
                DSMenuRow(title: "raid_type".localized(), value: viewModel.settings.qnapType.displayName, selection: Binding(
                    get: { viewModel.settings.qnapType },
                    set: { value in withAnimation(motion) { viewModel.settings.qnapType = value } }
                )) {
                    ForEach(QNAPRaidType.types(for: viewModel.settings.qnapOS)) { Text($0.displayName).tag($0) }
                }
                .accessibilityIdentifier("qnapType")
                .dsFormRow()
                if viewModel.settings.qnapType.width != nil {
                    CountStepper(
                        title: "qnap_groups".localized(),
                        value: Binding(
                            get: { viewModel.settings.qnapGroups },
                            set: { value in withAnimation(motion) { viewModel.settings.qnapGroups = value } }
                        ),
                        range: QNAPCalculator.groupsRange,
                        identifier: "qnapGroups"
                    )
                    .dsFormRow()
                }
            case .btrfs:
                EmptyView()
            }
        } header: {
            DSFormHeader(title: "nas_setup".localized())
        }
    }

    // MARK: Suggestion

    @ViewBuilder private var suggestion: some View {
        if viewModel.result.warningMessage == nil, let suggestion = viewModel.suggestion {
            Section {
                Button {
                    withAnimation(motion) { viewModel.applySuggestion() }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(NASView.describe(suggestion))
                            .fontWeight(.semibold)
                            .foregroundStyle(DS.accent)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Text(NASView.signed(suggestion.gain))
                            .dsSmallFigure()
                            .contentTransition(.numericText())
                    }
                }
                .accessibilityIdentifier("applySuggestion")
                .dsFormRow()
            } header: {
                DSFormHeader(title: "suggestion_header".localized())
            }
        }
    }

    // MARK: Current setup

    @ViewBuilder private var currentSetup: some View {
        if viewModel.hasSavedCurrent {
            Section {
                Text(NASView.baseline(viewModel.currentSummary))
                    .dsType(14, weight: 400)
                    .foregroundStyle(DS.ink2)
                    .accessibilityIdentifier("currentBaseline")
                    .dsFormRow()
                if let delta = viewModel.usableDelta {
                    LabeledContent("usable_capacity".localized()) {
                        Text(NASView.signed(delta))
                            .dsSmallFigure()
                            .contentTransition(.numericText())
                    }
                    .accessibilityIdentifier("usableDelta")
                    .dsFormRow()
                    saveAsCurrentButton
                    Button("revert".localized(), role: .destructive) { confirmingRevert = true }
                        .accessibilityIdentifier("revertToCurrent")
                        .confirmationDialog("revert_confirm_title".localized(), isPresented: $confirmingRevert, titleVisibility: .visible) {
                            Button("revert".localized(), role: .destructive) {
                                withAnimation(motion) { viewModel.revertToCurrent() }
                            }
                            Button("cancel".localized(), role: .cancel) {}
                        }
                        .dsActionRow(color: DS.danger)
                }
            } header: {
                DSFormHeader(title: "compared_header".localized())
            }
        } else {
            Section {
                saveAsCurrentButton
            } header: {
                DSFormHeader(title: "compared_header".localized())
            } footer: {
                Text("save_current_prompt_footer".localized())
                    .dsType(13.5)
                    .foregroundStyle(DS.ink3)
                    .dsFooter()
            }
        }
    }

    private var saveAsCurrentButton: some View {
        Button("save_as_current".localized()) {
            withAnimation(motion) { viewModel.saveAsCurrent() }
        }
        .accessibilityIdentifier("saveAsCurrent")
        .dsActionRow()
    }

    // MARK: Drives

    private var drives: some View {
        Section {
            ForEach(Array(viewModel.bays.enumerated()), id: \.offset) { index, size in
                bayRow(index, size: size)
                    .id(index == viewModel.bays.count - 1 ? "dsEnd" : "bay\(index)")
            }
        } header: {
            DSFormHeader(title: "drives_section".localized())
        } footer: {
            if viewModel.system == .unraid || viewModel.system == .snapraid {
                Text("parity_promotion_note".localized())
                    .dsType(13.5)
                    .foregroundStyle(DS.ink3)
                    .dsFooter(bottom: 24)
                    .accessibilityIdentifier("parityPromotionNote")
            }
        }
    }

    private func bayRow(_ index: Int, size: Double?) -> some View {
        Menu {
            ForEach(NASViewModel.commonSizes, id: \.self) { option in
                Button {
                    withAnimation(motion) { viewModel.setSize(option, forBay: index) }
                } label: {
                    if size == option {
                        Label(NASView.tb(option), systemImage: "checkmark")
                    } else {
                        Text(NASView.tb(option))
                    }
                }
            }
            Divider()
            Button("custom_size".localized()) {
                customSizeText = (size ?? 8).formatted(.number.precision(.fractionLength(0...1)))
                customSizeBay = index
            }
            if size != nil {
                Button("remove_drive".localized(), role: .destructive) {
                    withAnimation(motion) { viewModel.setSize(nil, forBay: index) }
                }
            }
        } label: {
            HStack {
                Text(String(format: "bay_n".localized(), index + 1))
                    .foregroundStyle(DS.ink)
                Spacer(minLength: 8)
                DSSelectValue(text: size.map(NASView.tb) ?? "empty_bay".localized(), isAccent: size != nil, isPlaceholder: size == nil)
            }
        }
        .accessibilityIdentifier("bay\(index + 1)")
        .dsFormRow()
    }
}

// MARK: - Results

/// The answer: one enormous number, the bays to scale, and what it costs.
struct DatasheetResults: View {
    let result: BayResult
    let system: NASSystem
    /// A line under the raw-capacity line, such as QNAP's smallest-drive rule.
    var note: String? = nil
    @Binding var figureVisible: Bool
    @State private var width: CGFloat = 0

    private var isValid: Bool { result.warningMessage == nil }

    /// 40% of the column, between 96 and 200 pt; longer values step down.
    private var figureSize: CGFloat {
        let text = NASView.tb(result.usableCapacity)
        let base = min(200, max(96, width * 0.40))
        return text.count > 5 ? max(72, base * 5 / CGFloat(text.count)) : base
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("usable_capacity".localized())
                    .dsGroupLabel()
                Text(isValid ? NASView.tb(result.usableCapacity) : "–")
                    .dsType(figureSize, weight: 900, width: 62, scales: false)
                    .foregroundStyle(isValid ? DS.ink : DS.ink3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                    // Archivo's line box is taller than its capitals; the design asks for 0.84.
                    .padding(.vertical, -figureSize * 0.10)
                    .padding(.top, 6)
                    .accessibilityIdentifier("nasUsableCapacity")
                    .onScrollVisibilityChange(threshold: 0.2) { visible in
                        withAnimation(.easeOut(duration: 0.2)) { figureVisible = visible }
                    }
                if result.rawCapacity > 0 {
                    Text(String(
                        format: "raw_and_efficiency".localized(),
                        NASView.tb(result.rawCapacity),
                        result.efficiency.formatted(.percent.precision(.fractionLength(0)))
                    ))
                    .dsType(15, weight: 600)
                    .foregroundStyle(DS.ink2)
                    .padding(.top, 10)
                }
                if let note {
                    Text(note)
                        .dsType(15, weight: 600)
                        .foregroundStyle(DS.ink2)
                        .padding(.top, 4)
                        .accessibilityIdentifier("qnapSmallestNote")
                }
            }
            .accessibilityElement(children: .combine)
            .modifier(InvalidSetupPrefix(active: !isValid))

            DatasheetBayDiagram(bays: result.bays)
                .padding(.top, 22)

            if isValid {
                VStack(spacing: 0) {
                    DSHairline()
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 17))
                            .foregroundStyle(DS.ink)
                            .accessibilityHidden(true)
                        Text("drive_failures_tolerated".localized())
                            .dsType(15, weight: 600)
                            .foregroundStyle(DS.ink2)
                        Spacer(minLength: 8)
                        Text(result.failuresTolerated.formatted())
                            .dsSmallFigure()
                            .contentTransition(.numericText())
                    }
                    .frame(minHeight: 52)
                    DSHairline()
                }
                .padding(.top, 18)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("failuresTolerated")
            }

            if isValid, result.unusedCapacity > 0 {
                HStack(alignment: .center, spacing: 8) {
                    DSSegment(role: .unused, compact: true)
                        .frame(width: 14, height: 12)
                        .accessibilityHidden(true)
                    Text(String(format: "unused_summary".localized(), NASView.tb(result.unusedCapacity)))
                        .dsType(15, weight: 600)
                        .foregroundStyle(DS.ink)
                }
                .padding(.top, 14)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("unusedSummary")
            }

            if isValid, result.usableCapacity > 0 {
                Group {
                    if let estimate = result.zfsEstimate {
                        Text(String(format: "zfs_reported_note".localized(), CapacitySummary.binaryBytes(estimate.reportedBytes, unit: .tb)))
                            .accessibilityIdentifier("zfsReportedNote")
                    } else {
                        Text(String(format: "binary_capacity_note".localized(), CapacitySummary.binaryCapacity(result.usableCapacity, unit: .tb)))
                    }
                }
                .dsType(13.5)
                .foregroundStyle(DS.ink3)
                .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

// MARK: - Bay diagram

/// Each bay to scale, in monochrome patterns, with the legend beneath.
struct DatasheetBayDiagram: View {
    let bays: [[BaySegment]?]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0

    private let maxHeight: CGFloat = 132
    private let spacing: CGFloat = 8
    private let minColumn: CGFloat = 38

    private var largest: Double {
        max(bays.compactMap { $0?.reduce(0) { $0 + $1.size } }.max() ?? 1, 0.001)
    }

    private var presentRoles: [SegmentRole] {
        let all = Set(bays.compactMap { $0 }.flatMap { $0.map(\.role) })
        return [.data, .parity, .mirror, .unused].filter(all.contains)
    }

    private var rows: [Range<Int>] {
        AdaptiveLayout.bayRows(count: bays.count, width: width, minColumn: minColumn, spacing: spacing, wrap: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(rows, id: \.lowerBound) { row in
                    HStack(alignment: .bottom, spacing: spacing) {
                        ForEach(row, id: \.self) { index in bayColumn(index) }
                    }
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: bays)

            HStack(spacing: 16) {
                ForEach(presentRoles, id: \.self) { role in
                    HStack(spacing: 6) {
                        DSSegment(role: role, compact: true)
                            .frame(width: 14, height: 12)
                        Text(SegmentSwatch.name(of: role))
                            .dsType(13, weight: 600)
                            .foregroundStyle(DS.ink2)
                    }
                }
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func total(_ segments: [BaySegment]) -> Double {
        segments.reduce(0) { $0 + $1.size }
    }

    private func bayColumn(_ index: Int) -> some View {
        let segments = bays[index]
        return VStack(alignment: .leading, spacing: 6) {
            Group {
                if let segments {
                    let height = maxHeight * total(segments) / largest
                    VStack(spacing: 3) {
                        ForEach(Array(segments.enumerated().reversed()), id: \.offset) { _, segment in
                            DSSegment(role: segment.role)
                                .frame(height: max(3, height * segment.size / max(total(segments), 0.001) - 3))
                        }
                    }
                    .frame(height: height, alignment: .bottom)
                } else {
                    Rectangle()
                        .strokeBorder(DS.ink3, style: StrokeStyle(lineWidth: DS.outline, dash: [4, 3]))
                        .frame(height: maxHeight * 0.18)
                }
            }
            .frame(maxWidth: 64)
            .frame(height: maxHeight, alignment: .bottom)

            Text(segments.map { NASView.tb(total($0)) } ?? "empty_bay".localized())
                .dsType(13, weight: 600)
                .foregroundStyle(DS.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: "bay_n".localized(), index + 1) + ", " + (segments.map { NASView.tb(total($0)) } ?? "empty_bay".localized()))
    }
}

// MARK: - Shell

/// The system tab bar and navigation bars, with Archivo titles and the accent tint.
struct DatasheetRoot: View {
    @AppStorage("selectedTab") private var selectedTab = "raid"

    init() {
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: DSFont.font(size: 36, weight: 700, width: 80)]
        bar.titleTextAttributes = [.font: DSFont.font(size: 17, weight: 700, width: 100)]
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("tab_raid".localized(), systemImage: "square.stack.3d.up", value: "raid") {
                NavigationStack { DatasheetRAIDView() }
            }
            Tab("tab_nas".localized(), systemImage: "externaldrive.connected.to.line.below", value: "nas") {
                NavigationStack { DatasheetNASView() }
            }
        }
        .tint(DS.accent)
        .onAppear {
            if !["raid", "nas"].contains(selectedTab) { selectedTab = "raid" }
        }
    }
}

#Preview {
    DatasheetRoot()
}
