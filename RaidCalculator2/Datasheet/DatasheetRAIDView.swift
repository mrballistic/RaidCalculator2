//
//  DatasheetRAIDView.swift
//  RaidCalculator2
//
//  SPIKE (throwaway): the RAID tab as "native widgets, Datasheet look", for
//  comparison with the NAS tab's fully custom version. The bones are system:
//  a Form with Sections, the segmented Picker, Stepper, Menu and TextField.
//  Only the ground, rules, type, the figure and the data marks are Datasheet.
//  Not done here: iPad two columns, large-text layouts, the groups-as-rows strip.
//

import SwiftUI

struct DatasheetRAIDView: View {
    @State private var viewModel = RaidCalculatorViewModel()
    @State private var showingInfo = false
    @State private var awaitingDriveSize = false
    @State private var figureVisible = true
    @State private var width: CGFloat = 0
    @State private var twoColumns = false
    @State private var notesRequest = 0
    @FocusState private var sizeFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var motion: Animation? { reduceMotion ? nil : .snappy }

    /// Scroll target for the drive-size row.
    private static let driveSizeRow = "driveSizeRow"

    var body: some View {
        ScrollViewReader { proxy in
            form.dsScrollsToEndForScreenshots(proxy)
                .onChange(of: sizeFieldFocused) { _, focused in
                    guard focused else { return }
                    // Once the keyboard is up, bring the row and its footer
                    // (where the “Enter a drive size.” prompt shows) above it.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(400))
                        withAnimation(motion) { proxy.scrollTo(Self.driveSizeRow, anchor: .center) }
                    }
                }
                // Emptying the field adds the prompt under the row: keep both in view.
                .onChange(of: awaitingDriveSize) { _, awaiting in
                    guard awaiting, sizeFieldFocused else { return }
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(150))
                        withAnimation(motion) { proxy.scrollTo(Self.driveSizeRow, anchor: .center) }
                    }
                }
                .onChange(of: notesRequest) {
                    withAnimation(motion) { proxy.scrollTo("dsNotes", anchor: .top) }
                }
        }
        // Spike aid: SPIKE_SHOW=info (or compare, on NAS) opens that sheet at launch.
        .task {
            let show = ProcessInfo.processInfo.environment["SPIKE_SHOW"]
            if show == "info" || show == "about" { if twoColumns { notesRequest += 1 } else { showingInfo = true } }
        }
    }

    private var form: some View {
        DSColumns(twoColumns: $twoColumns) {
            answer
        } inputs: {
            level
            drives
        } extras: {
            ratings
        } notes: {
            DatasheetInfoBand(topic: .level(viewModel.selectedLevel))
        }
        .navigationTitle(viewModel.selectedLevel.displayName)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if twoColumns { notesRequest += 1 } else { showingInfo = true }
                } label: {
                    Label(String(format: "about_level".localized(), viewModel.selectedLevel.displayName), systemImage: "info")
                }
                .accessibilityIdentifier("raidInfo")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !figureVisible, isValid {
                DSResultBar(value: figureText)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("done".localized()) { sizeFieldFocused = false }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.selection, trigger: viewModel.selectedLevel)
        .sensoryFeedback(.success, trigger: viewModel.result.warningMessage == nil) { wasValid, isValid in !wasValid && isValid }
        .sheet(isPresented: $showingInfo) { DatasheetInfoSheet(topic: .level(viewModel.selectedLevel)) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    // MARK: Answer

    private var isValid: Bool { viewModel.result.warningMessage == nil && !awaitingDriveSize }

    private var figureText: String {
        CapacitySummary.capacity(viewModel.result.usableCapacity, unit: viewModel.unit.rawValue).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    private var figureSize: CGFloat {
        let base = min(200, max(96, ((twoColumns ? width / 2 : width) - DS.margin * 2) * 0.40))
        return figureText.count > 5 ? max(72, base * 5 / CGFloat(figureText.count)) : base
    }

    @ViewBuilder private var answer: some View {
        let result = viewModel.result
        Section {
            DSCornerGuard()
            VStack(alignment: .leading, spacing: 0) {
                if awaitingDriveSize {
                    Label("enter_drive_size".localized(), systemImage: "pencil")
                        .dsType(15, weight: 600)
                        .foregroundStyle(DS.ink)
                        .padding(.bottom, 12)
                        .accessibilityIdentifier("enterDriveSize")
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("usable_capacity".localized())
                        .dsGroupLabel()
                    Text(isValid ? figureText : "–")
                        .dsType(figureSize, weight: 900, width: 62, scales: false)
                        .foregroundStyle(isValid ? DS.ink : DS.ink3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                        .padding(.vertical, -figureSize * 0.10)
                        .padding(.top, 6)
                        // Spoken with ordinary spaces: the no-break space is only there to keep the figure on one line.
                        .accessibilityLabel(isValid ? CapacitySummary.capacity(viewModel.result.usableCapacity, unit: viewModel.unit.rawValue) : "–")
                        .accessibilityIdentifier("usableCapacity")
                        .onScrollVisibilityChange(threshold: 0.2) { visible in
                            withAnimation(.easeOut(duration: 0.2)) { figureVisible = visible }
                        }
                    Text(String(
                        format: "raw_and_efficiency".localized(),
                        CapacitySummary.capacity(result.rawCapacity, unit: viewModel.unit.rawValue),
                        result.efficiency.formatted(.percent.precision(.fractionLength(0)))
                    ))
                    .dsType(15, weight: 600)
                    .foregroundStyle(DS.ink2)
                    .padding(.top, 10)
                }
                .accessibilityElement(children: .combine)
                .modifier(InvalidSetupPrefix(active: result.warningMessage != nil))

                if !result.driveRoles.isEmpty {
                    DriveStrip(roles: result.driveRoles, groupSize: result.groupSize)
                        .padding(.top, 22)
                }

                if isValid, result.usableCapacity > 0 {
                    Group {
                        if let estimate = result.zfsEstimate {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(format: "zfs_reported_note".localized(), CapacitySummary.binaryBytes(estimate.reportedBytes, unit: viewModel.unit)))
                                    .accessibilityIdentifier("zfsReportedNote")
                                    // The info sheet's caveat, for VoiceOver users who don't open it.
                                    .accessibilityHint("zfs_estimate_hint".localized())
                                if estimate.paddingLoss > 0.01 {
                                    Text(String(format: "zfs_padding_note".localized(), estimate.paddingLoss.formatted(.percent.precision(.fractionLength(0)))))
                                }
                            }
                            .contentTransition(.numericText())
                        } else {
                            Text(String(format: "binary_capacity_note".localized(), CapacitySummary.binaryCapacity(result.usableCapacity, unit: viewModel.unit)))
                        }
                    }
                    .dsType(13.5)
                    .foregroundStyle(DS.ink3)
                    .padding(.top, 14)
                }
            }
            .dsFormRow(separator: false)

            if result.warningMessage == nil {
                // One line when it fits; otherwise the label above the value.
                // The value is never shortened to make it fit (FR-18).
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 17))
                        .foregroundStyle(DS.ink)
                        .accessibilityHidden(true)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            failuresTitle.lineLimit(1)
                            Spacer(minLength: 0)
                            failuresValue.lineLimit(1)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            failuresTitle
                            failuresValue
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("failuresTolerated")
                .dsFormRow()
            }
            advice
        }
    }

    private var failuresTitle: some View {
        Text("drive_failures_tolerated".localized())
            .dsType(15, weight: 600)
            .foregroundStyle(DS.ink2)
    }

    private var failuresValue: some View {
        Text(viewModel.result.failuresTolerated)
            .dsSmallFigure(viewModel.result.failuresTolerated.count > 3 ? 17 : 24)
            .contentTransition(.numericText())
    }

    // MARK: Advice

    @ViewBuilder private var advice: some View {
        let result = viewModel.result
        if let warning = result.warningMessage {
            Group {
                DSNotice(kind: .error, text: warning)
                    .accessibilityIdentifier("configurationWarning")
                    .dsFormRow(separator: false)
                if let suggested = result.suggestedDriveCount, suggested != viewModel.driveCount {
                    Button(result.suggestedDriveCountGroups.map { String(format: "use_drive_count_groups".localized(), suggested, $0) }
                           ?? String(format: "use_drive_count".localized(), suggested)) {
                        withAnimation(motion) { viewModel.applySuggestedDriveCount() }
                    }
                    .accessibilityIdentifier("applySuggestedDriveCount")
                    .dsActionRow()
                }
                if let suggested = result.suggestedGroups, suggested != viewModel.groups {
                    Button(suggested == 1 ? "use_one_group".localized() : String(format: "use_group_count".localized(), suggested)) {
                        withAnimation(motion) { viewModel.applySuggestedGroups() }
                    }
                    .accessibilityIdentifier("applySuggestedGroups")
                    .dsActionRow()
                }
            }
        } else if viewModel.rebuildCaution != nil || viewModel.wideZFSGroupWidth != nil {
            Group {
                switch viewModel.rebuildCaution {
                case .suggest(let safer):
                    DSNotice(kind: .advice, text: String(format: "rebuild_caution_level".localized(), viewModel.selectedLevel.displayName, safer.displayName))
                        .accessibilityHint("advisory_hint".localized())
                        .dsFormRow(separator: false)
                    Button(String(format: "use_level".localized(), safer.displayName)) {
                        withAnimation(motion) { viewModel.selectedLevel = safer }
                    }
                    .accessibilityIdentifier("applyRebuildSuggestion")
                    .dsActionRow()
                case .warnOnly:
                    DSNotice(kind: .advice, text: String(
                        format: (viewModel.selectedLevel == .raid5 ? "rebuild_caution_add_drive" : "rebuild_caution_narrow").localized(),
                        viewModel.selectedLevel.displayName
                    ))
                    .accessibilityHint("advisory_hint".localized())
                    .accessibilityIdentifier("narrowGroupCaution")
                    .dsFormRow(separator: false)
                case nil:
                    EmptyView()
                }
                if let width = viewModel.wideZFSGroupWidth {
                    DSNotice(kind: .advice, text: String(format: (viewModel.groups > 1 ? "wide_zfs_group_caution" : "wide_zfs_group_caution_single").localized(), width))
                        .accessibilityHint("advisory_hint".localized())
                        .accessibilityIdentifier("wideGroupCaution")
                        .dsFormRow(separator: false)
                }
            }
            .transition(.opacity)
        }
    }

    // MARK: Level

    private var level: some View {
        Section {
          // Segmented controls stay near 13 pt at accessibility sizes, so there
          // one menu holds every level, nested and ZFS included.
          if dynamicTypeSize.isAccessibilitySize {
            Picker("raid_level".localized(), selection: Binding(
                get: { viewModel.selectedLevel },
                set: { level in withAnimation(motion) { viewModel.selectedLevel = level } }
            )) {
                ForEach(RaidLevel.levels(in: .standard)) { Text($0.displayName).tag($0) }
                Section("nested_levels".localized()) {
                    ForEach(RaidLevel.levels(in: .nested)) { Text($0.displayName).tag($0) }
                }
                Section("zfs_levels".localized()) {
                    ForEach(RaidLevel.levels(in: .zfs)) { Text($0.displayName).tag($0) }
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("levelPicker")
            .dsFormRow()
          } else {
            Picker("raid_level".localized(), selection: Binding(
                get: { viewModel.selectedLevel.family == .standard ? viewModel.selectedLevel : nil },
                set: { if let level = $0 { withAnimation(motion) { viewModel.selectedLevel = level } } }
            )) {
                ForEach(RaidLevel.levels(in: .standard)) { level in
                    Text(level.shortLabel)
                        .tag(Optional(level))
                        .accessibilityLabel(level.displayName)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .dsFormRow()

            Menu {
                Section("nested_levels".localized()) {
                    ForEach(RaidLevel.levels(in: .nested)) { levelButton($0) }
                }
                Section("zfs_levels".localized()) {
                    ForEach(RaidLevel.levels(in: .zfs)) { levelButton($0) }
                }
            } label: {
                HStack {
                    Text("more_levels".localized())
                        .foregroundStyle(DS.ink)
                    Spacer(minLength: 8)
                    DSSelectValue(
                        text: viewModel.selectedLevel.family != .standard ? viewModel.selectedLevel.displayName : "",
                        isAccent: true
                    )
                }
            }
            .accessibilityIdentifier("moreLevels")
            .dsFormRow()
          }
        } header: {
            DSFormHeader(title: "raid_level".localized())
        }
    }

    private func levelButton(_ level: RaidLevel) -> some View {
        Button {
            withAnimation(motion) { viewModel.selectedLevel = level }
        } label: {
            if viewModel.selectedLevel == level {
                Label(level.displayName, systemImage: "checkmark")
            } else {
                Text(level.displayName)
            }
        }
        .accessibilityAddTraits(viewModel.selectedLevel == level ? .isSelected : [])
    }

    // MARK: Drives

    private var drives: some View {
        Section {
            CountStepper(
                title: "number_of_drives".localized(),
                value: $viewModel.driveCount,
                range: RaidCalculatorViewModel.driveCountRange,
                identifier: "driveCount"
            )
            .dsFormRow()

            if viewModel.selectedLevel.usesGroups {
                CountStepper(
                    title: "groups".localized(),
                    value: Binding(
                        get: { viewModel.groups },
                        set: { value in withAnimation(motion) { viewModel.groups = value } }
                    ),
                    range: 1...max(1, viewModel.driveCount),
                    identifier: "groupCount"
                )
                .sensoryFeedback(.selection, trigger: viewModel.groups)
                .dsFormRow()
            }

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("drive_size".localized())
                        driveSizeControls
                    }
                } else {
                    // Not LabeledContent: outside a Form it folds the label into the field for VoiceOver.
                    HStack(spacing: 12) {
                        Text("drive_size".localized())
                        Spacer(minLength: 8)
                        driveSizeControls
                    }
                }
            }
            .dsFormRow()
            .id(Self.driveSizeRow)
        } header: {
            DSFormHeader(title: "drive_configuration".localized())
        } footer: {
            let showsLayout = viewModel.selectedLevel.usesGroups && viewModel.result.warningMessage == nil
            if awaitingDriveSize || showsLayout {
                VStack(alignment: .leading, spacing: 4) {
                    // The answer's prompt can be under the keyboard; this one sits by the field.
                    if awaitingDriveSize {
                        Text("enter_drive_size".localized())
                            .accessibilityIdentifier("enterDriveSizeFooter")
                    }
                    if showsLayout {
                        let groups = max(viewModel.groups, 1)
                        let width = viewModel.driveCount / groups
                        Text(groups == 1
                             ? String(format: "group_layout_single".localized(), width)
                             : String(format: "group_layout".localized(), groups, width))
                    }
                }
                .dsType(13.5)
                .foregroundStyle(DS.ink3)
                .dsFooter()
            }
        }
        .onChange(of: awaitingDriveSize) { _, awaiting in
            if awaiting { AccessibilityNotification.Announcement("enter_drive_size".localized()).post() }
        }
    }

    private var driveSizeControls: some View {
        HStack(spacing: 12) {
            DriveSizeField(value: $viewModel.driveSize, focus: $sizeFieldFocused, isAwaitingValue: $awaitingDriveSize)
                .frame(minWidth: 56, maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 140)

            let units = Picker(selection: $viewModel.unit) {
                ForEach(CapacityUnit.allCases) { Text($0.rawValue).tag($0) }
            } label: {
                Text("drive_size".localized())
            }
            .labelsHidden()

            // The “Drive Size” title above the row is the visible label.
            if dynamicTypeSize.isAccessibilitySize {
                units.pickerStyle(.menu).accessibilityIdentifier("unitPicker")
            } else {
                units.pickerStyle(.segmented).fixedSize()
            }
        }
    }

    // MARK: Ratings

    private var ratings: some View {
        Section {
            DSRatingRow(title: "speed".localized(), rating: viewModel.result.speedRating)
            DSRatingRow(title: "availability".localized(), rating: viewModel.result.availabilityRating)
                .id("dsEnd")
        } header: {
            DSFormHeader(title: "ratings".localized())
        } footer: {
            Text("ratings_footnote".localized())
                .dsType(13.5)
                .foregroundStyle(DS.ink3)
                .dsFooter(bottom: 24)
        }
    }
}

// MARK: - Form dressing

extension EnvironmentValues {
    /// True in the wide layout, where sections sit in plain stacks inside one
    /// scroll view instead of in a Form.
    @Entry var dsStacked = false
}

private struct DSFormRow: ViewModifier {
    let separator: Bool
    @Environment(\.dsStacked) private var stacked

    func body(content: Content) -> some View {
        if stacked {
            content
                .foregroundStyle(DS.ink)
                .frame(minHeight: separator ? 30 : nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { if separator { DSHairline() } }
        } else {
            content
                .foregroundStyle(DS.ink)
                .frame(minHeight: separator ? 30 : nil)
                .listRowBackground(DS.paper)
                .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0))
                .listRowSeparator(separator ? .visible : .hidden, edges: .bottom)
                .listRowSeparator(.hidden, edges: .top)
                .listRowSeparatorTint(DS.rule)
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
        }
    }
}

private struct DSFooter: ViewModifier {
    let bottom: CGFloat
    @Environment(\.dsStacked) private var stacked

    func body(content: Content) -> some View {
        if stacked {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
                .padding(.bottom, bottom)
        } else {
            content.listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: bottom, trailing: 0))
        }
    }
}

/// Label at the leading edge, value at the trailing one, as a Form lays them out.
struct DSSpreadLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 12) {
            configuration.label
            Spacer(minLength: 8)
            configuration.content
        }
    }
}

/// The answer, pinned above the tab bar on Liquid Glass once the figure has
/// scrolled away.
struct DSResultBar: View {
    let value: String

    var body: some View {
        // Centred, not on the figure's baseline: the small label reads as sitting low otherwise.
        HStack(alignment: .center) {
            Text("usable_capacity".localized())
                .dsType(12.5, weight: 800)
                .textCase(.uppercase)
                .kerning(1.25)
            Spacer()
            Text(value)
                .dsType(24, weight: 900, width: 75)
                .contentTransition(.numericText())
        }
        .foregroundStyle(DS.ink)
        .padding(.horizontal, 22)
        .frame(height: 52)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: 480)
        .padding(.horizontal, DS.margin)
        .padding(.bottom, 8)
        .transition(.opacity)
        .accessibilityElement(children: .combine)
        // A fixed-height bar, like the tab bar under it: the full-size figure is one scroll up.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// A select row: label left, the chosen value on a glass capsule right; the
/// whole row opens the system menu.
struct DSMenuRow<Value: Hashable, Options: View>: View {
    let title: String
    let value: String
    @Binding var selection: Value
    @ViewBuilder let options: Options

    var body: some View {
        Menu {
            Picker(title, selection: $selection) { options }
        } label: {
            HStack {
                Text(title).foregroundStyle(DS.ink)
                Spacer(minLength: 8)
                DSSelectValue(text: value, isAccent: true)
            }
            .contentShape(Rectangle())
        }
    }
}

/// A section header: the 3 pt rule, then the group label.
struct DSFormHeader: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DSSectionRule()
            Text(title).dsGroupLabel()
        }
        .padding(.top, 28)
        .padding(.bottom, 4)
        .listRowInsets(EdgeInsets())
    }
}

/// The system rounds the first row of a section, which clips square content
/// in its corner. This empty row takes the rounding instead.
struct DSCornerGuard: View {
    var body: some View {
        Color.clear
            .frame(height: 1)
            .listRowInsets(EdgeInsets())
            .listRowBackground(DS.paper)
            .listRowSeparator(.hidden)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The Form itself: paper ground, page margins, Archivo inside system controls.
    func dsForm() -> some View {
        self
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(DS.paper)
            .tint(DS.accent)
            .contentMargins(.top, 0, for: .scrollContent)
            .contentMargins(.horizontal, DS.margin, for: .scrollContent)
            .listSectionSpacing(0)
            .environment(\.defaultMinListRowHeight, 0)
            .dsDefaultFont()
    }

    /// Spike aid: launched with SPIKE_SCROLL set, jump to the row tagged "dsEnd",
    /// so a screenshot can show the scrolled state.
    func dsScrollsToEndForScreenshots(_ proxy: ScrollViewProxy) -> some View {
        task {
            guard ProcessInfo.processInfo.environment["SPIKE_SCROLL"] != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            withAnimation { proxy.scrollTo("dsEnd", anchor: .bottom) }
        }
    }

    /// A row holding one Liquid Glass button, labelled in the accent.
    func dsActionRow(color: Color = DS.accent) -> some View {
        self
            .buttonStyle(.glass)
            .foregroundStyle(color)
            .fontWeight(.semibold)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsFormRow(separator: false)
    }

    /// A row on the paper ground, edge to edge, with a hairline beneath: a
    /// Form row normally, a plain stacked row in the wide layout.
    func dsFormRow(separator: Bool = true) -> some View {
        modifier(DSFormRow(separator: separator))
    }

    /// A section footer note's spacing, in a Form or stacked.
    func dsFooter(bottom: CGFloat = 0) -> some View {
        modifier(DSFooter(bottom: bottom))
    }
}
