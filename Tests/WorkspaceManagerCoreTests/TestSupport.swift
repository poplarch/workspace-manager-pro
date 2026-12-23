import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
    if !condition() {
        fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
        exit(1)
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, file: String = #file, line: Int = #line) {
    if actual != expected {
        fputs("FAIL [\(file):\(line)]: \(message) — expected '\(expected)', got '\(actual)'\n", stderr)
        exit(1)
    }
}

func withTempDir(_ body: (URL) throws -> Void) throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("wm_test_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try body(tmp)
}
