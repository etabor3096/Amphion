import SwiftUI

/// All Songs and one chip per folder, each with its song count, then New Folder (US-16, demo `03-library`). A chip
/// narrows the Library to its folder. Pressing and holding a folder's chip offers Rename and Delete.
struct FolderChips: View {
    @Environment(SongsModel.self) private var cloud
    /// `nil` is All Songs.
    let chosen: SongFolder?
    let choose: (SongFolder?) -> Void
    let onNew: () -> Void
    let onRename: (SongFolder) -> Void
    let onDelete: (SongFolder) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FolderChip(name: String(localized: "All Songs"), count: cloud.count(in: nil), selected: chosen == nil) { choose(nil) }
                    .accessibilityIdentifier("folder-all")
                ForEach(cloud.folders) { folder in
                    FolderChip(name: folder.name, count: cloud.count(in: folder.id), selected: chosen?.id == folder.id) {
                        choose(folder)
                    }
                    .contextMenu {
                        Button("Rename", systemImage: "pencil") { onRename(folder) }
                        Button("Delete", systemImage: "trash", role: .destructive) { onDelete(folder) }
                    }
                    .accessibilityIdentifier("folder-\(folder.name)")
                }
                Button(action: onNew) {
                    Label("New Folder", systemImage: "plus")
                        .amphionType(.label)
                        .foregroundStyle(ColorToken.primary.color)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .overlay(
                            Capsule().strokeBorder(
                                ColorToken.primary.color, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("new-folder")
            }
        }
        // The row scrolls sideways inside the screen's padding, so a long list of folders isn't cut off at the edge.
        .padding(.horizontal, -24)
        .contentMargins(.horizontal, 24, for: .scrollContent)
    }
}

private struct FolderChip: View {
    let name: String
    let count: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(name).amphionType(.label)
                Text("\(count)")
                    .amphionType(.caption)
                    .foregroundStyle(selected ? Color.white.opacity(0.85) : ColorToken.muted.color)
            }
            .foregroundStyle(selected ? Color.white : ColorToken.text.color)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(selected ? ColorToken.primary.color : ColorToken.surface.color, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Color.clear : ColorToken.border.color))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count == 1 ? "\(name), 1 song" : "\(name), \(count) songs")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The chosen folder's name, with its Rename and Delete in a menu, so they can be found without a long press.
struct FolderHeader: View {
    let folder: SongFolder
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack {
            Label(folder.name, systemImage: "folder")
                .amphionType(.subheading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("folder-heading")
            Spacer()
            Menu {
                Button("Rename folder", systemImage: "pencil", action: onRename)
                    .accessibilityIdentifier("rename-folder")
                Button("Delete folder", systemImage: "trash", role: .destructive, action: onDelete)
                    .accessibilityIdentifier("delete-folder")
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ColorToken.muted.color)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More actions for the folder \(folder.name)")
            .accessibilityIdentifier("folder-more")
        }
    }
}

/// A folder with no songs yet (demo `empty-folder-state`).
struct EmptyFolder: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "folder")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(ColorToken.primary.color)
                .accessibilityHidden(true)
            Text("No songs in this folder yet.")
                .amphionType(.bodyLarge)
            Text("Add a new song or move one here from its menu.")
                .amphionType(.body)
                .foregroundStyle(ColorToken.muted.color)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ColorToken.border.color))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("empty-folder")
    }
}
