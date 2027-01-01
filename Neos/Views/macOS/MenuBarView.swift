import SwiftUI
import NeosDomain

struct MenuBarView: View {
    let state: AppState
    let playerVM: PlayerViewModel
    let speakerVM: SpeakerListViewModel
    let homeVM: HomeViewModel
    @Environment(\.openWindow) private var openWindow

    /// Opened many times a day: the shelves are asked again only once they are this old.
    private let shelfMaxAge: TimeInterval = 60

    var body: some View {
        VStack(spacing: 0) {
            // Now playing
            NowPlayingBanner(
                state: state,
                onSeek: { position in playerVM.seek(to: position) }
            )

            Divider()

            // Transport controls
            PlayerControlView(state: state, viewModel: playerVM)
                .padding(.vertical, DS.Spacing.sm)

            // Volume
            VolumeControlView(state: state, viewModel: playerVM)
                .padding(.bottom, DS.Spacing.sm)

            Divider()

            if state.isConnected {
                shelves
            }

            // Speaker picker: every speaker visible, wrapping rather than scrolling off the edge
            if state.isConnected && state.displayPlayers.count > 1 {
                WrapLayout(spacing: DS.Spacing.sm) {
                    ForEach(state.displayPlayers) { player in
                        Button(action: { speakerVM.selectPlayer(player) }) {
                            Text(state.displayName(for: player))
                                .typography(.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, DS.Spacing.sm)
                                .padding(.vertical, DS.Spacing.xs)
                                .background(
                                    player.pid == state.selectedPlayerID
                                        ? DS.Colors.accent.opacity(0.2)
                                        : Color.clear,
                                    in: Capsule()
                                )
                                .foregroundStyle(
                                    player.pid == state.selectedPlayerID
                                        ? DS.Colors.accent : .secondary
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("menuBar.speaker.\(player.pid)")
                    }
                }
                .padding(.horizontal, DS.Spacing.md)
                .padding(.vertical, DS.Spacing.sm)
                Divider()
            }

            HStack(spacing: 0) {
                ConnectionStatusView(state: state)
                Spacer()
                TextActionButton(title: "Open Neos", accessibilityID: AccessibilityID.MenuBar.openWindowButton) {
                    MainWindow.show(opening: openWindow)
                }
                .padding(.trailing, DS.Spacing.lg)
            }
        }
        .frame(width: 280)
        // App is dark-only; force it here so the popover stays legible under the light OS theme.
        .background(DS.Colors.background)
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottom) { ToastOverlay(state: state) }
        .onAppear {
            playerVM.resyncPlaybackState()
            homeVM.loadPersonalContent(olderThan: shelfMaxAge)
        }
        .onChange(of: state.isConnected) { _, isConnected in
            if isConnected { homeVM.loadPersonalContent(olderThan: shelfMaxAge) }
        }
    }

    // MARK: - Shelves

    @ViewBuilder
    private var shelves: some View {
        if !homeVM.favorites.isEmpty || !homeVM.recentlyPlayed.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                if !homeVM.favorites.isEmpty {
                    MenuBarShelf(
                        title: "Favorites", items: homeVM.favorites, sid: HEOSConstants.favoritesSID,
                        accessibilityID: AccessibilityID.MenuBar.favorites
                    ) { item, sid in
                        homeVM.playItem(item, sid: sid)
                    }
                }
                if !homeVM.recentlyPlayed.isEmpty {
                    MenuBarShelf(
                        title: "History", items: homeVM.recentlyPlayed, sid: HEOSConstants.historySID,
                        accessibilityID: AccessibilityID.MenuBar.history
                    ) { item, sid in
                        homeVM.playItem(item, sid: sid)
                    }
                }
            }
            .padding(.vertical, DS.Spacing.md)

            Divider()
        }
    }
}
