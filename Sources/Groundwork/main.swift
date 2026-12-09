import AppKit
import GroundworkCore

// `Groundwork --check`: the report in a terminal; nothing is changed.
if CommandLine.arguments.contains("--check") {
    let config = Config.store().load().value ?? Config()
    let done = DispatchSemaphore(value: 0)
    Task.detached {
        let context = await Context.gather(LiveSystem(), config: config)
        let results = await Inspection.run(context)
        print(Inspection.text(results))
        done.signal()
    }
    done.wait()
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
