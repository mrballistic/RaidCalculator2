//
//  RaidCalculator2App.swift
//  RaidCalculator2
//
//  Created by todd.greco on 11/22/25.
//

import SwiftUI

@main
struct RaidCalculator2App: App {
    @AppStorage("selectedTab") private var selectedTab = "raid"

    var body: some Scene {
        WindowGroup {
            // SPIKE: the Datasheet screens in the system tab bar. `git checkout main` for the real app.
            DatasheetRoot()
        }
    }
}
