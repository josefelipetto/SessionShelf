import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    if CommandLine.arguments.contains("--diagnose") { exit(diagnose()) }
    if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--render-demo" {
        do { try renderDemo(to: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)); exit(0) }
        catch { fputs("Erro ao renderizar exemplos: \(error)\n", stderr); exit(1) }
    }
    let controller = AppController()
    app.delegate = controller
    withExtendedLifetime(controller) { app.run() }
}
