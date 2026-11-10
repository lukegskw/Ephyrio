import Testing
@testable import JellyCore

@Test func versionIsNotEmpty() {
    #expect(!JellyCoreInfo.version.isEmpty)
}
