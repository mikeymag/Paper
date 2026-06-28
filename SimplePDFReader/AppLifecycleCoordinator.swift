//
//  AppLifecycleCoordinator.swift
//  SimplePDFReader
//

import AppKit

final class AppLifecycleCoordinator: NSObject, NSApplicationDelegate {
    static var shouldCancelTermination: (() -> Bool)?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Self.shouldCancelTermination?() == true {
            return .terminateCancel
        }

        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
