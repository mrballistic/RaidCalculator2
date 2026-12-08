//
//  DatasheetSheets.swift
//  RaidCalculator2
//
//  SPIKE (throwaway): the info sheet and the system comparison in the
//  Datasheet look, on system Lists, plus the comparison grid the wide layout
//  shows beside the results. Same strings and identifiers as the originals.
//

import SwiftUI

// MARK: - Info

struct DatasheetInfoSheet: View {
    let topic: InfoTopic
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                textSection("overview".localized()) {
                    Text(text("description"))
                        .dsType(16)
                        .foregroundStyle(DS.ink)
                        .dsFormRow(separator: false)
                }
                bulletSection("pros".localized(), lines("pros"), symbol: "plus")
                bulletSection("cons".localized(), lines("cons"), symbol: "minus")
                bulletSection("typical_use_cases".localized(), lines("use_cases"), symbol: "arrow.forward")

                if let calculation = optionalText("calculation") {
                    textSection("how_calculated".localized()) {
                        Text(calculation)
                            .dsType(16)
                            .foregroundStyle(DS.ink)
                            .accessibilityIdentifier("howCalculated")
                            .dsFormRow(separator: false)
                    }
                }

                if let ratings = topic.ratings {
                    Section {
                        DSRatingRow(title: "speed".localized(), rating: ratings.speed)
                        DSRatingRow(title: "availability".localized(), rating: ratings.availability)
                    } header: {
                        DSFormHeader(title: "performance_ratings".localized())
                    } footer: {
                        note("ratings_footnote".localized())
                    }
                }

                if let footnote {
                    Section {
                    } footer: {
                        note(footnote).accessibilityIdentifier("infoFootnote")
                    }
                }

                Section {
                    DSCornerGuard()
                    DSWordmark()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                        .dsFormRow(separator: false)
                    DSAboutLinks()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .dsFormRow(separator: false)
                        .id("aboutApp")
                    DSCornerGuard()
                } header: {
                    DSFormHeader(title: "about_app".localized())
                } footer: {
                    // The sheet's bottom corners follow the screen's, and the system
                    // draws them; the space below keeps the version clear of the curve.
                    DSVersionLine().dsFooter(bottom: 36)
                }
            }
            .dsForm()
            .navigationTitle(topic.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                        .accessibilityIdentifier("closeInfo")
                }
            }
            // Spike aid: SPIKE_SHOW=about opens the sheet scrolled to its last section.
            .task {
                guard ProcessInfo.processInfo.environment["SPIKE_SHOW"] == "about" else { return }
                try? await Task.sleep(for: .seconds(1))
                proxy.scrollTo("aboutApp", anchor: .bottom)
            }
            }
        }
        .presentationBackground(DS.paper)
    }

    private func textSection(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        Section {
            DSCornerGuard()
            content()
            DSCornerGuard()
        } header: {
            DSFormHeader(title: title)
        }
    }

    /// One line per row, marked in ink: the accent is for things you can touch.
    private func bulletSection(_ title: String, _ items: [String], symbol: String) -> some View {
        Section {
            DSCornerGuard()
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(DS.ink)
                        .frame(width: 16)
                        .accessibilityHidden(true)
                    Text(item)
                        .dsType(16)
                        .foregroundStyle(DS.ink)
                    Spacer(minLength: 0)
                }
                .dsFormRow()
            }
        } header: {
            DSFormHeader(title: title)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .dsType(13.5)
            .foregroundStyle(DS.ink3)
            .dsFooter(bottom: 8)
    }

    private var footnote: String? { topic.footnoteKey.flatMap { optionalKey($0) } }

    private func text(_ field: String) -> String { "\(topic.keyPrefix)_\(field)".localized() }

    private func lines(_ field: String) -> [String] {
        text(field).split(separator: "\n").map { String($0) }
    }

    private func optionalText(_ field: String) -> String? { optionalKey("\(topic.keyPrefix)_\(field)") }

    private func optionalKey(_ key: String) -> String? {
        let value = key.localized()
        return value == key ? nil : value
    }
}

// MARK: - Ratings

/// Five 14 pt squares: ink for the score, outlined for the rest, then the word.
struct DSRatingRow: View {
    let title: String
    let rating: Int
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var label: String { RaidCalculator.ratingLabel(rating) }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // Title, squares and word each get their own line, so none breaks mid-word.
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                    squares
                    word
                }
            } else {
                LabeledContent {
                    HStack(spacing: 10) {
                        squares
                        word
                    }
                } label: {
                    Text(title)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: "rating_accessibility".localized(), title, rating, label))
        .dsFormRow()
    }

    private var word: some View {
        Text(label)
            .dsType(15, weight: 600)
            .foregroundStyle(DS.ink2)
    }

    private var squares: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { step in
                Rectangle()
                    .fill(step <= rating ? DS.ink : .clear)
                    .overlay(Rectangle().strokeBorder(step <= rating ? DS.ink : DS.ink3, lineWidth: DS.outline))
                    .frame(width: 14, height: 14)
            }
        }
    }
}

// MARK: - Comparison

/// One system's answer. A setup that can't work shows its warning, not a number.
struct DatasheetComparisonCell: View {
    let comparison: NASComparison
    let isCurrent: Bool
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(comparison.system.displayName)
                    .dsType(compact ? 15 : 17, weight: 700, width: 88)
                    .foregroundStyle(DS.ink)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(DS.accent)
                        .accessibilityHidden(true)
                }
            }
            if comparison.isValid {
                Text(NASView.tb(comparison.usableCapacity))
                    .dsSmallFigure(compact ? 26 : 34)
                    .contentTransition(.numericText())
                Group {
                    Text(String(format: "compare_failures".localized(), comparison.failuresTolerated))
                    if comparison.unusedCapacity > 0 {
                        Text(String(format: "compare_unused".localized(), NASView.tb(comparison.unusedCapacity)))
                    }
                }
                .dsType(14, weight: 600)
                .foregroundStyle(DS.ink2)
            } else if let warning = comparison.warningMessage {
                Text(warning)
                    .dsType(14, weight: 600)
                    .foregroundStyle(DS.ink2)
            }
            Group {
                if let limit = comparison.bayLimit {
                    Text(String(format: "compare_first_bays".localized(), limit))
                }
                if let all = comparison.readsAllBays {
                    Text(String(format: "compare_all_bays".localized(), all))
                }
            }
            .dsType(13)
            .foregroundStyle(DS.ink3)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityHint(isCurrent ? "" : "compare_hint".localized())
    }
}

/// iPhone: rows in a sheet. The choice is applied after the sheet closes.
struct DatasheetComparisonSheet: View {
    let comparison: [NASComparison]
    let current: NASSystem
    let select: (NASSystem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var detent: PresentationDetent = .large

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DSCornerGuard()
                    ForEach(comparison) { row in
                        Button {
                            select(row.system)
                            dismiss()
                        } label: {
                            HStack(alignment: .center) {
                                DatasheetComparisonCell(comparison: row, isCurrent: row.system == current)
                                if row.system != current {
                                    Image(systemName: "chevron.forward")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(DS.accent)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityIdentifier("compare_\(row.system.rawValue)")
                        .dsFormRow()
                    }
                    DSCornerGuard()
                } header: {
                    DSFormHeader(title: "compare_header".localized())
                }
            }
            .dsForm()
            .navigationTitle("compare_systems".localized())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                        .accessibilityIdentifier("closeCompare")
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationBackground(DS.paper)
    }
}

/// Wide layout: the systems side by side under the results, wrapping as needed.
struct DatasheetComparisonColumns: View {
    let comparison: [NASComparison]
    let current: NASSystem
    let select: (NASSystem) -> Void
    @ScaledMetric(relativeTo: .headline) private var column: CGFloat = 150

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: column), spacing: 16, alignment: .top)],
            alignment: .leading,
            spacing: 18
        ) {
            ForEach(comparison) { row in
                Button {
                    select(row.system)
                } label: {
                    DatasheetComparisonCell(comparison: row, isCurrent: row.system == current, compact: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("compare_\(row.system.rawValue)")
            }
        }
    }
}

// MARK: - Wide layout

/// Results beside inputs once the window is wide and tall enough, with the
/// notes in a band beneath both and the whole page in one scroll. One Form
/// otherwise, where the notes stay in the info sheet.
struct DSColumns<Results: View, Inputs: View, Extras: View, Notes: View>: View {
    @Binding var twoColumns: Bool
    @ViewBuilder var results: Results
    @ViewBuilder var inputs: Inputs
    /// Results that matter less than the inputs: under the results when
    /// wide, after the inputs in one column.
    @ViewBuilder var extras: Extras
    @ViewBuilder var notes: Notes
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var size: CGSize = .zero

    private var wide: Bool {
        AdaptiveLayout.usesTwoColumns(isRegularWidth: horizontalSizeClass == .regular, width: size.width, height: size.height)
    }

    var body: some View {
        Group {
            if wide {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: 0) {
                            VStack(alignment: .leading, spacing: 0) { results; extras }
                                .padding(.trailing, 28)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                            VStack(alignment: .leading, spacing: 0) { inputs }
                                .padding(.leading, 28)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .overlay { Rectangle().fill(DS.rule).frame(width: 1) }
                        notes
                            .id("dsNotes")
                    }
                    .padding(.horizontal, DS.margin)
                    .padding(.bottom, 40)
                }
                .background(DS.paper.ignoresSafeArea())
                .tint(DS.accent)
                .dsDefaultFont()
                .environment(\.dsStacked, true)
                .labeledContentStyle(DSSpreadLabeledContentStyle())
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("twoColumnLayout")
            } else {
                Form {
                    results
                    inputs
                    extras
                }
                .dsForm()
            }
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            CGSize(width: proxy.size.width,
                   height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom)
        } action: { size = $0 }
        .onChange(of: wide, initial: true) { _, now in twoColumns = now }
    }
}

// MARK: - Notes band

/// The info sheet's copy as a full-width band under the columns: what the
/// level or system is, what it's good and bad at, and how the figure is made.
struct DatasheetInfoBand: View {
    let topic: InfoTopic

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DSSectionRule()
            Text(String(format: "about_level".localized(), topic.title))
                .dsType(24, weight: 700, width: 80)
                .foregroundStyle(DS.ink)
                .padding(.top, 14)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("infoTitle")

            HStack(alignment: .top, spacing: 36) {
                column {
                    block("overview".localized()) { paragraph(text("description")) }
                    if let calculation = optionalText("calculation") {
                        block("how_calculated".localized()) {
                            paragraph(calculation).accessibilityIdentifier("howCalculated")
                        }
                    }
                }
                column {
                    block("pros".localized()) { bullets(lines("pros"), symbol: "plus") }
                    block("cons".localized()) { bullets(lines("cons"), symbol: "minus") }
                }
                column {
                    block("typical_use_cases".localized()) { bullets(lines("use_cases"), symbol: "arrow.forward") }
                }
            }
            .padding(.top, 6)

            if let footnote {
                Text(footnote)
                    .dsType(13.5)
                    .foregroundStyle(DS.ink3)
                    .padding(.top, 24)
                    .accessibilityIdentifier("infoFootnote")
            }

            DSHairline().padding(.top, 28)
            HStack(alignment: .center, spacing: 20) {
                DSWordmark()
                DSAboutLinks()
                Spacer(minLength: 0)
                DSVersionLine()
            }
            .padding(.top, 16)
        }
        .padding(.top, 44)
    }

    private func column(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func block(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).dsGroupLabel().accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(.top, 20)
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .dsType(16)
            .foregroundStyle(DS.ink)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func bullets(_ items: [String], symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(DS.ink)
                        .frame(width: 14)
                        .accessibilityHidden(true)
                    Text(item)
                        .dsType(16)
                        .foregroundStyle(DS.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 9)
                .overlay(alignment: .bottom) { DSHairline() }
            }
        }
    }

    private var footnote: String? { topic.footnoteKey.flatMap { optionalKey($0) } }

    private func text(_ field: String) -> String { "\(topic.keyPrefix)_\(field)".localized() }

    private func lines(_ field: String) -> [String] {
        text(field).split(separator: "\n").map { String($0) }
    }

    private func optionalText(_ field: String) -> String? { optionalKey("\(topic.keyPrefix)_\(field)") }

    private func optionalKey(_ key: String) -> String? {
        let value = key.localized()
        return value == key ? nil : value
    }
}
