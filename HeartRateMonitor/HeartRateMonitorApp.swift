//
//  HeartRateMonitorApp.swift
//  HeartRateMonitor
//
//  PPG tabanli nabiz olcer uygulamasi
//

import SwiftUI

@main
struct HeartRateMonitorApp: App {
    @StateObject private var localization = LocalizationManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(localization)
                .environment(\.locale, Locale(identifier: localization.localeIdentifier))
                .preferredColorScheme(.dark)
        }
    }
}
