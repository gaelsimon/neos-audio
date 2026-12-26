import SwiftUI
#if APP_STORE
import StoreKit
#endif

extension View {
    /// Asks for a review a moment after music was started, when it is time. Only the App Store builds ask.
    func asksForReview(state: AppState) -> some View {
        #if APP_STORE
        modifier(ReviewRequest(state: state))
        #else
        self
        #endif
    }
}

#if APP_STORE
private struct ReviewRequest: ViewModifier {
    let state: AppState
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    /// Read after a wait, where the environment value captured with the task would be the old one.
    @State private var isFront = false
    private let prompt = ReviewPrompt()

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase, initial: true) { _, phase in
            isFront = phase == .active
        }
        .task(id: state.playback.musicStarts) {
            guard state.playback.musicStarts > 0, prompt.noteMusicStarted() else { return }
            try? await Task.sleep(for: .seconds(8))
            // Not over silence or a window in the background, and once when two windows are open.
            guard !Task.isCancelled, state.isPlaying, isFront, prompt.isDue else { return }
            requestReview()
            prompt.markAsked()
        }
    }
}
#endif
