import AppKit
import Foundation
import WorkspaceManagerCore

enum AppKitSmokeTests {
    static func run() throws {
        // 1. Verify offline rich-media assets exist in workspace Resources/
        let cwd = FileManager.default.currentDirectoryPath
        let mermaidPath = (cwd as NSString).appendingPathComponent("Resources/mermaid.min.js")
        let katexJsPath = (cwd as NSString).appendingPathComponent("Resources/katex/katex.min.js")
        let katexCssPath = (cwd as NSString).appendingPathComponent("Resources/katex/katex.min.css")
        if FileManager.default.fileExists(atPath: (cwd as NSString).appendingPathComponent("Package.swift")) {
            expect(FileManager.default.fileExists(atPath: mermaidPath), "Resources/mermaid.min.js exists")
            expect(FileManager.default.fileExists(atPath: katexJsPath), "Resources/katex/katex.min.js exists")
            expect(FileManager.default.fileExists(atPath: katexCssPath), "Resources/katex/katex.min.css exists")
            let coreDir = (cwd as NSString).appendingPathComponent("Sources/WorkspaceManagerCore")
            let sources = try FileManager.default.contentsOfDirectory(atPath: coreDir)
            for name in sources where name.hasSuffix(".swift") {
                let text = try String(contentsOfFile: (coreDir as NSString).appendingPathComponent(name), encoding: .utf8)
                expect(!text.contains("import SwiftUI"), "\(name) does not import SwiftUI")
                expect(!text.contains("static let dateFormatter"), "\(name) does not share a DateFormatter")
            }
        }

        // 2. NSTextView undo coalescing & programmatic clear smoke test
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        tv.allowsUndo = true
        tv.string = "测试文本"
        expectEqual(tv.string, "测试文本", "NSTextView string set")
        tv.breakUndoCoalescing()
        tv.undoManager?.removeAllActions()
        tv.string = ""
        expectEqual(tv.string, "", "NSTextView cleared")
        expectEqual(tv.undoManager?.canUndo ?? false, false, "NSTextView undo stack cleared after submit")

        print("  [PASS] appkit_and_assets_smoke")
    }
}
