import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onOpenURLs: (([URL]) -> Void)?
    private var pendingURLs: [URL] = []

    func application(_ application: NSApplication, open urls: [URL]) {
        if let onOpenURLs {
            onOpenURLs(urls)
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }

    func consumePendingURLs() -> [URL] {
        let copy = pendingURLs
        pendingURLs.removeAll()
        return copy
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct ImageCompareApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var vm = CompareViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(vm: vm)
                .frame(minWidth: 960, minHeight: 620)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    appDelegate.onOpenURLs = { urls in
                        if let first = urls.first {
                            Task { @MainActor in
                                vm.openDroppedURL(first)
                            }
                        }
                    }
                    if let first = appDelegate.consumePendingURLs().first {
                        vm.openDroppedURL(first)
                    }
                    // Also check CLI folder/file argument if launched from terminal
                    let args = CommandLine.arguments.dropFirst()
                    if let path = args.first(where: { !$0.hasPrefix("-") }),
                       FileManager.default.fileExists(atPath: path) {
                        vm.openDroppedURL(URL(fileURLWithPath: path))
                    }
                }
        }
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Folder…") {
                    vm.chooseFolder()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Reload Folder") {
                    vm.reloadCurrentFolder()
                }
                .keyboardShortcut("r", modifiers: .command)
            }

            CommandGroup(replacing: .undoRedo) {
                Button("Undo") {
                    vm.undoLastDelete()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(vm.undoStack.isEmpty)
            }

            CommandMenu("Navigate") {
                Button("Previous Group") {
                    vm.goPrevious()
                }
                .keyboardShortcut(.leftArrow, modifiers: [])

                Button("Next Group") {
                    vm.goNext()
                }
                .keyboardShortcut(.rightArrow, modifiers: [])

                Divider()

                Button("Toggle Sidebar") {
                    vm.showSidebar.toggle()
                }
                .keyboardShortcut("b", modifiers: .command)

                Button("Toggle Side-by-Side / Split Curtain") {
                    vm.viewMode = (vm.viewMode == .sideBySide) ? .splitCurtain : .sideBySide
                }
                .keyboardShortcut("\\", modifiers: .command)

                Button("Swap Left and Right") {
                    vm.swapPanes()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("Zoom In") { vm.zoomIn() }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Zoom Out") { vm.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Fit to Window") { vm.resetZoomAndPan() }
                    .keyboardShortcut("0", modifiers: .command)
            }

            CommandMenu("Actions") {
                Button("Move Left Variant to Trash") {
                    vm.deleteLeft()
                }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(vm.leftVariant == nil)

                Button("Move Right Variant to Trash") {
                    vm.deleteRight()
                }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(vm.rightVariant == nil)

                Button("Move Both Variants to Trash") {
                    vm.deleteBoth()
                }
                .keyboardShortcut("3", modifiers: .command)
                .disabled(!vm.canDeleteBoth)

                Divider()

                Button("Swap Left & Right Types") {
                    vm.swapTypes()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(!vm.canSwapTypes)

                Button("Keep Preferred (U > X > Original) & Trash Others") {
                    vm.keepPreferredAndTrashOthers()
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!(vm.currentGroup?.hasMultipleVariants ?? false))
            }
        }
    }
}
