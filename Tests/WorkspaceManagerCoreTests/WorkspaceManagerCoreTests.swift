import Foundation
import WorkspaceManagerCore

@main
struct TestRunner {
    static func main() throws {
        print("Running CoreUtilsTests...")
        try CoreUtilsTests.run()

        print("Running RepositoryAndFilesTests...")
        try RepositoryAndFilesTests.run()

        print("Running AIStoreAndModelsTests...")
        try AIStoreAndModelsTests.run()

        print("Running MarkdownAndMediaTests...")
        try MarkdownAndMediaTests.run()

        print("Running AppKitSmokeTests...")
        try AppKitSmokeTests.run()

        print("Running PipelineAndGapsTests...")
        try PipelineAndGapsTests.run()

        print("Running ACPProtocolTests...")
        try ACPProtocolTests.run()

        print("Running ProseLayoutTests...")
        try ProseLayoutTests.run()

        print("Running DiagramLayoutTests...")
        try DiagramLayoutTests.run()

        print("Running SessionScrollPolicyTests...")
        try SessionScrollPolicyTests.run()

        print("ALL 10 TEST SUITES PASSED!")
    }
}
