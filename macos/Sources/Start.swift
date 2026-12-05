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

    static func option(_ name: String) -> String? {
        CommandLine.arguments.first { $0.hasPrefix(name) }.map { String($0.dropFirst(name.count)) }
    }

    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.contains("--version") { print(AppInfo.version); return }
        if args.contains("--help") || args.contains("-h") { print(usage); return }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        if let folder = option("--self-test="), !folder.isEmpty {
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
