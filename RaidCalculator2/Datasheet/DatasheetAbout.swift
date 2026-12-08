//
//  DatasheetAbout.swift
//  RaidCalculator2
//
//  The end of every info panel: the site, a share sheet, and which build this is.
//

import SwiftUI

enum AppInfo {
    static let site = URL(string: "https://nascalculator.com")!
    static let siteLabel = "nascalculator.com"

    /// Marketing version, e.g. “2.0”.
    static var version: String { value("CFBundleShortVersionString") }
    /// Build number: the commit count, set by deploy.yml and scripts/ios-testflight.sh; 1 for a build from Xcode.
    static var build: String { value("CFBundleVersion") }

    static var versionLine: String { String(format: "version_build".localized(), version, build) }

    private static func value(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "?"
    }
}

/// The NAS Calculator wordmark, as the site draws it (www wordmark.svg): the
/// bar mark in the accent, the letters in ink. Two template images on one
/// artboard, so they register when stacked.
struct DSWordmark: View {
    var height: CGFloat = 20

    var body: some View {
        ZStack {
            Image("WordmarkBars").resizable().scaledToFit().foregroundStyle(DS.accent)
            Image("WordmarkLetters").resizable().scaledToFit().foregroundStyle(DS.ink)
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("NAS Calculator")
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("aboutWordmark")
    }
}

/// The site link and the share button, side by side where they fit.
struct DSAboutLinks: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { links }
            VStack(alignment: .leading, spacing: 10) { links }
        }
        .buttonStyle(.glass)
        .foregroundStyle(DS.accent)
        .fontWeight(.semibold)
    }

    @ViewBuilder private var links: some View {
        Link(destination: AppInfo.site) {
            Label(AppInfo.siteLabel, systemImage: "arrow.up.forward")
        }
        .accessibilityIdentifier("aboutSite")

        ShareLink(item: AppInfo.site, message: Text("share_message".localized())) {
            Label("share_app".localized(), systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("aboutShare")
    }
}

struct DSVersionLine: View {
    var body: some View {
        Text(AppInfo.versionLine)
            .dsType(13.5)
            .foregroundStyle(DS.ink3)
            .monospacedDigit()
            .accessibilityIdentifier("aboutVersion")
    }
}
