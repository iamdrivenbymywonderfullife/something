import AppKit
import Foundation

// Verify the actual unzipped, signed application on the build host, without enabling the follower.
@main struct LaunchTest {
    @MainActor static func main() throws {
        let binary = URL(fileURLWithPath: CommandLine.arguments[1])
        let task = Process()
        task.executableURL = binary
        try task.run()
        defer { if task.isRunning { task.terminate() } }
        let deadline = Date().addingTimeInterval(30)
        while task.isRunning && deadline.timeIntervalSinceNow > 0 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            if let instance = NSRunningApplication(processIdentifier: task.processIdentifier),
               instance.isFinishedLaunching, instance.bundleIdentifier == "io.github.iamdrivenbymywonderfullife.something.pointer" {
                RunLoop.main.run(until: Date().addingTimeInterval(1.2))
                if !task.isRunning { break }
                print("Unzipped macOS app finished launching on the build host")
                _ = instance.terminate()
                let stopBy = Date().addingTimeInterval(3)
                while task.isRunning && stopBy.timeIntervalSinceNow > 0 {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                }
                return
            }
        }
        throw NSError(domain:"App did not finish launching",code:1)
    }
}
