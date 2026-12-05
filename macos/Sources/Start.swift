// The start of the program. Without options: the window. Options (from Terminal):
//   --version                 the version, then nothing else
//   --self-test=<folder>      the self-test (SelfTest.swift), with --phase=1 or --phase=2; its own files in <folder>
import AppKit

@main
enum Main {
    static let usage = """
        Plate Kinetics Analysis (macOS)
          open the program:     open "/Applications/Plate Kinetics Analysis.app"   (or double-click a .pkd file)
          its version:          PlateKineticsAnalysis --version
          the self-test:        PlateKineticsAnalysis --self-test=<folder> --phase=1   (then --phase=2)
        """

    /// The self-test on a machine nobody watches: a crash prints where it happened before the program ends.
    static func printCrashes() {
        NSSetUncaughtExceptionHandler { exception in
            let text = "uncaught exception " + exception.name.rawValue + ": " + (exception.reason ?? "") + "\n" + exception.callStackSymbols.joined(separator: "\n") + "\n"
            FileHandle.standardError.write(Data(text.utf8))
        }
        for s in [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE] {
            signal(s) { sig in
                let text = "crash: signal " + String(sig) + "\n" + Thread.callStackSymbols.joined(separator: "\n") + "\n"
                FileHandle.standardError.write(Data(text.utf8))
                signal(sig, SIG_DFL)
                raise(sig)
            }
        }
    }

    static func option(_ name: String) -> String? {
        CommandLine.arguments.first { $0.hasPrefix(name) }.map { String($0.dropFirst(name.count)) }
    }

    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.contains("--version") { print(AppInfo.version); return }
        if args.contains("--help") || args.contains("-h") { print(usage); return }
        // an Objective-C exception ends the program where it is thrown (with a crash report) instead of being swallowed
        // by the run loop: swallowed inside a task, it leaves Swift's concurrency in a state that crashes or hangs later
        UserDefaults.standard.register(defaults: ["NSApplicationCrashOnExceptions": true])
        let app = NSApplication.shared
        let delegate = AppDelegate()
        if let folder = option("--self-test="), !folder.isEmpty {
            Log.echo = true
            printCrashes()
            let out = URL(fileURLWithPath: folder, isDirectory: true)
            try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            AppInfo.dataFolderOverride = out.appendingPathComponent("profile", isDirectory: true)
            let test = SelfTest(out: out, phase: Int(option("--phase=") ?? "1") ?? 1)
            test.app = delegate
            delegate.selfTest = test
        }
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}
