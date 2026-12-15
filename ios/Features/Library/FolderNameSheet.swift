import SwiftUI

/// Names a new folder or renames one (US-16, demo `03-library`). Save is off until the name is usable: not blank, at
/// most 60 characters, and not the name of another folder.
struct FolderNameSheet: View {
    let title: String
    /// Whether another folder already has the name.
    let isTaken: (String) -> Bool
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @FocusState private var focused: Bool

    init(title: String, name: String = "", isTaken: @escaping (String) -> Bool, onSave: @escaping (String) -> Void) {
        self.title = title
        self.isTaken = isTaken
        self.onSave = onSave
        _name = State(initialValue: name)
    }

    private var problem: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > SongFolder.maxNameLength {
            return String(localized: "Folder names can be up to \(SongFolder.maxNameLength) characters.")
        }
        if !trimmed.isEmpty, isTaken(trimmed) { return String(localized: "You already have a folder with this name.") }
        return nil
    }

    private var valid: String? { problem == nil ? SongFolder.validName(name) : nil }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Keep related songs together, like a set list or a student's songs.")
                    .amphionType(.body)
                    .foregroundStyle(ColorToken.muted.color)
                Text("Folder name").amphionType(.label).accessibilityHidden(true)
                TextField("e.g., Worship Set", text: $name)
                    .amphionType(.bodyLarge)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(save)
                    .textInputAutocapitalization(.words)
                    .padding(14)
                    .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
                    .contentShape(Rectangle())
                    .onTapGesture { focused = true }
                    .accessibilityLabel("Folder name")
                    .accessibilityIdentifier("folder-name")
                if let problem {
                    Text(problem)
                        .amphionType(.caption)
                        .foregroundStyle(ReadableColor.error.color)
                        .accessibilityIdentifier("folder-name-problem")
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(ColorToken.text.color)
            .background(ColorToken.background.color.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .opaqueNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("folder-name-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(valid == nil)
                        .accessibilityIdentifier("folder-name-save")
                }
            }
            .onAppear { focused = true }
        }
        .sheetDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        guard let valid else { return }
        onSave(valid)
        dismiss()
    }
}
