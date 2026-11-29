import AppKit

// `Lookout --render-previews <dir>` writes PNGs of every overlay state (light and dark)
// for design review, then exits.
if let i = CommandLine.arguments.firstIndex(of: "--render-previews"), CommandLine.arguments.count > i + 1 {
    MainActor.assumeIsolated { PreviewRenderer.render(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    exit(0)
}

let app = NSApplication.shared
let controller = MainActor.assumeIsolated { AppController() }
app.delegate = controller
app.setActivationPolicy(.accessory)  // menu-bar only, no Dock icon
app.run()
