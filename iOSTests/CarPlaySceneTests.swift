import CarPlay
import Testing
import UIKit
@testable import JellyBeat

@MainActor @Suite struct CarPlaySceneTests {
    @Test func theBuiltAppDeclaresACarPlaySceneWhoseDelegateExists() throws {
        let manifest = try #require(Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest") as? [String: Any])
        #expect(manifest["UIApplicationSupportsMultipleScenes"] as? Bool == true)
        let roles = try #require(manifest["UISceneConfigurations"] as? [String: Any])
        let scenes = try #require(roles[UISceneSession.Role.carTemplateApplication.rawValue] as? [[String: Any]])
        #expect(scenes.count == 1)
        let scene = try #require(scenes.first)
        #expect(scene["UISceneConfigurationName"] as? String == "CarPlay")
        #expect(scene["UISceneClassName"] as? String == "CPTemplateApplicationScene")
        let delegateName = try #require(scene["UISceneDelegateClassName"] as? String)
        let delegateClass = try #require(NSClassFromString(delegateName))
        #expect(ObjectIdentifier(delegateClass) == ObjectIdentifier(CarPlaySceneDelegate.self))
    }

    @Test func carPlayConnectionsUseTheTemplateSceneAndItsDelegate() throws {
        let configuration = JellyBeatAppDelegate.configuration(for: .carTemplateApplication)
        #expect(configuration.name == "CarPlay")
        #expect(configuration.role == UISceneSession.Role.carTemplateApplication)
        let sceneClass = try #require(configuration.sceneClass)
        let delegateClass = try #require(configuration.delegateClass)
        #expect(ObjectIdentifier(sceneClass) == ObjectIdentifier(CPTemplateApplicationScene.self))
        #expect(ObjectIdentifier(delegateClass) == ObjectIdentifier(CarPlaySceneDelegate.self))
    }

    @Test func phoneConnectionsLeaveTheSceneDelegateToSwiftUI() {
        let configuration = JellyBeatAppDelegate.configuration(for: .windowApplication)
        #expect(configuration.role == .windowApplication)
        #expect(configuration.name == nil)
        #expect(configuration.delegateClass == nil, "SwiftUI must install its delegate once, without rewrapping itself")
    }
}
