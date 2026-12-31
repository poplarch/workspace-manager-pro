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

        print("Running UXDisplayHelpersTests...")
        try UXDisplayHelpersTests.run()

        print("Running WindowGeometryPolicyTests...")
        try WindowGeometryPolicyTests.run()

        print("Running RegressionCoverageTests...")
        try RegressionCoverageTests.run()

        print("Running SettingsLayoutTests...")
        try SettingsLayoutTests.run()

        print("Running SessionExportTests...")
        try SessionExportTests.run()

        print("Running FeedbackHelperTests...")
        try FeedbackHelperTests.run()

        print("ALL 16 TEST SUITES PASSED!")
    }
}
