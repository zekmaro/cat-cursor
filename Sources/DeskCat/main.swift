import AppKit

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--filmstrip"), i + 1 < args.count {
    try renderFilmstrip(to: args[i + 1])
    exit(0)
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
