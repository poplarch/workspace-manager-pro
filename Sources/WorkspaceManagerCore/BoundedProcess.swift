import Foundation

public enum ProcessRun: Equatable {
    case exited(status: Int32, output: Data)
    case timedOut
    case failedToStart
}

public enum BoundedProcess {
    /// Runs `process` and kills it if it is still running after `timeout` seconds.
    public static func run(_ process: Process, timeout: TimeInterval) -> ProcessRun {
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return .failedToStart
        }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
            return .timedOut
        }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        return .exited(status: process.terminationStatus, output: output)
    }
}

public enum HistoryScanGeneration {
    public static func shouldPublish(scan: Int, current: Int) -> Bool {
        scan == current
    }
}
