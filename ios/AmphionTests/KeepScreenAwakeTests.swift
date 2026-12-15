import SwiftUI
import XCTest

@testable import Amphion

@MainActor
final class KeepScreenAwakeTests: XCTestCase {
    func testTheScreenStaysOnOnlyWhileAskedTo() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let host = UIHostingController(rootView: AnyView(Color.clear.keepsScreenAwake(false)))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            UIApplication.shared.isIdleTimerDisabled = false
        }

        for awake in [true, false, true] {
            host.rootView = AnyView(Color.clear.keepsScreenAwake(awake))
            try await settles(to: awake)
        }
        host.rootView = AnyView(Color.clear)
        try await settles(to: false)
    }

    private func settles(to expected: Bool) async throws {
        for _ in 0..<100 where UIApplication.shared.isIdleTimerDisabled != expected {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(UIApplication.shared.isIdleTimerDisabled, expected)
    }
}
