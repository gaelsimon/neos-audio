import SwiftUI
import NeosDomain

/// A row of small covers in the menu bar: one click plays.
struct MenuBarShelf: View {
    let title: String
    let items: [BrowseItem]
    let sid: Int
    let accessibilityID: String
    let onPlay: (BrowseItem, Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text(title)
                .typography(.sidebarSection)

            FadingHorizontalScroll {
                // Not lazy: a lazy row takes any height, and the menu bar window gives it none.
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        MenuBarTile(item: item) { onPlay(item, item.sid ?? sid) }
                    }
                }
            }
        }
        .padding(.horizontal, DS.Spacing.lg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityID)
    }
}

private struct MenuBarTile: View {
    let item: BrowseItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                CachedAsyncImage(url: URL(string: item.resolvedImageURL)) {
                    RoundedRectangle(cornerRadius: DS.Radius.artwork)
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: DS.Icons.musicNote)
                                .typography(.bodyPrimary, color: DS.Colors.textTertiary)
                        }
                }
                .frame(width: DS.ImageSize.menuBarTile, height: DS.ImageSize.menuBarTile)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.artwork))

                Text(item.displayTitle)
                    .typography(.footnote, color: DS.Colors.textSecondary)
                    .lineLimit(1)
                    .frame(width: DS.ImageSize.menuBarTile, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var label: String {
        [item.displayTitle, item.artist ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
