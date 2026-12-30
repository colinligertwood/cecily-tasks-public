import Foundation
import Testing

/// The Mac app's sandbox: outgoing connections, which WebKit needs, and no incoming ones.
struct SandboxTests {
    @Test func theMacAppIsSandboxedWithOutgoingConnectionsOnly() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "CecilyTasks.entitlements")
        let entitlements = try #require(NSDictionary(contentsOf: file) as? [String: Any])
        #expect(entitlements["com.apple.security.app-sandbox"] as? Bool == true)
        #expect(entitlements["com.apple.security.network.client"] as? Bool == true, "WebKit needs it to show an event's notes")
        #expect(entitlements["com.apple.security.network.server"] == nil)
    }
}
