import AppKit

// `Lookout --render-previews <dir>` writes PNGs of every overlay state (light and dark)
// for design review, then exits.
if let i = CommandLine.arguments.firstIndex(of: "--render-previews"), CommandLine.arguments.count > i + 1 {
    MainActor.assumeIsolated { PreviewRenderer.render(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    exit(0)
}

// Hook management from the command line (used by install.sh / uninstall.sh).
let shim = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Lookout/bin/lookout-hook")
if CommandLine.arguments.contains("--install-hooks") {
    HookInstaller.install(shim: shim).forEach { print($0) }
    exit(0)
}
if CommandLine.arguments.contains("--uninstall-hooks") {
    HookInstaller.uninstall().forEach { print($0) }
    exit(0)
}

let app = NSApplication.shared
let controller = MainActor.assumeIsolated { AppController() }
app.delegate = controller
app.setActivationPolicy(.accessory)  // menu-bar only, no Dock icon
app.run()
