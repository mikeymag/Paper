//
//  BodhiPDFApp.swift
//  BodhiPDF
//
//  Created by mike on 2026/6/27.
//

import SwiftUI

@main
struct BodhiPDFApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycleCoordinator.self) private var appLifecycleCoordinator

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
