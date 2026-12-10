//
//  AppLifecycleCoordinator.swift
//  Paper
//

import AppKit

final class AppLifecycleCoordinator: NSObject, NSApplicationDelegate {
    static var shouldCancelTermination: (() -> Bool)?
    static var onOpenFiles: (([URL]) -> Void)? {
        didSet { scheduleOpenFiles() }
    }
    private static var pendingOpenFiles: [URL] = []
    private static var openDelivery: DispatchWorkItem?
    private var isPreparingToQuit = false
    private var isReadyToQuit = false

    func application(_ application: NSApplication, open urls: [URL]) {
        Self.pendingOpenFiles += urls
        Self.scheduleOpenFiles()
    }

    private static func scheduleOpenFiles() {
        guard onOpenFiles != nil, !pendingOpenFiles.isEmpty else { return }
        openDelivery?.cancel()
        let delivery = DispatchWorkItem {
            guard let onOpenFiles else { return }
            let files = pendingOpenFiles
            pendingOpenFiles = []
            onOpenFiles(files)
        }
        openDelivery = delivery
        // Launch Services may deliver file types from the same invocation in separate callbacks.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(45), execute: delivery)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isReadyToQuit { return .terminateNow }
        if isPreparingToQuit { return .terminateCancel }
        if Self.shouldCancelTermination?() == true {
            return .terminateCancel
        }

        isPreparingToQuit = true
        // The library finishes on the normal event loop, outside AppKit's termination wait.
        DispatchQueue.main.async { [weak self] in
            RegionFavoriteLibrary.shared.flush {
                guard let self else { return }
                self.isPreparingToQuit = false
                if let error = RegionFavoriteLibrary.shared.unsavedError {
                    let alert = NSAlert()
                    alert.messageText = "套索收藏尚未保存"
                    alert.informativeText = error
                    alert.addButton(withTitle: "取消退出")
                    alert.addButton(withTitle: "仍然退出")
                    guard alert.runModal() == .alertSecondButtonReturn else { return }
                }
                self.isReadyToQuit = true
                sender.terminate(nil)
            }
        }
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
