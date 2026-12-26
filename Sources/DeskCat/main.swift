import AppKit

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--filmstrip"), i + 1 < args.count {
    try renderFilmstrip(to: args[i + 1])
    exit(0)
}
if args.contains("--demo") {
    Demo.layout = args.contains("wide") ? .wide : args.contains("tall") ? .tall : .readme
    try Demo.film()
    exit(0)
}
if let i = args.firstIndex(of: "--art"), i + 1 < args.count { try Demo.art(to: args[i + 1]); exit(0) }
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
