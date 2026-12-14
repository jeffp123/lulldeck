import SwiftUI

/// Create a playlist (optionally with tracks) or edit one's name, description and visibility.
struct PlaylistDetailsSheet: View {
    enum Mode {
        case create(uris: [String])
        case edit(PlaylistSummary)
    }

    let mode: Mode

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var isPublic = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())
            Form {
                TextField("Name", text: $name)
                TextField("Description", text: $description, axis: .vertical)
                    .lineLimit(3...5)
                Toggle("Public", isOn: $isPublic)
            }
            .formStyle(.columns)
            if let error {
                Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isCreating ? "Create" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || saving)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            if case .edit(let playlist) = mode {
                name = playlist.name
                description = playlist.description.map(Formatting.plainText(fromHTML:)) ?? ""
                isPublic = playlist.isPublic ?? false
            }
        }
    }

    private var isCreating: Bool {
        if case .create = mode { return true }
        return false
    }

    private var title: String {
        switch mode {
        case .create(let uris): uris.isEmpty ? "New Playlist" : "New Playlist with \(uris.count) \(uris.count == 1 ? "Track" : "Tracks")"
        case .edit: "Edit Details"
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        saving = true
        Task {
            defer { saving = false }
            do {
                switch mode {
                case .create(let uris):
                    let playlist = try await model.library.createPlaylist(
                        name: trimmed, description: description, isPublic: isPublic, adding: uris)
                    model.navigator.sidebar = .playlist(id: playlist.id)
                case .edit(let playlist):
                    try await model.library.updatePlaylist(playlist, name: trimmed, description: description, isPublic: isPublic)
                }
                dismiss()
            } catch {
                self.error = AppModel.message(for: error)
            }
        }
    }
}
