import SwiftUI
import UIKit

extension View {
    /// Stops the screen locking while `awake` (US-12), and lets it lock again otherwise and once the view is gone.
    func keepsScreenAwake(_ awake: Bool) -> some View {
        modifier(ScreenAwake(awake: awake))
    }
}

private struct ScreenAwake: ViewModifier {
    let awake: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: awake, initial: true) { UIApplication.shared.isIdleTimerDisabled = awake }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
