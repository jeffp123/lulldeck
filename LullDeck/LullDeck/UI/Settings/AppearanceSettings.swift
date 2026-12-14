import AppKit
import SwiftUI

/// Pick a skin, see problems with your own skin files, and start a new one from a built-in.
struct AppearanceSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.skins
        Form {
            Section {
                Picker("Skin", selection: Binding(get: { store.current }, set: { store.select($0) })) {
                    ForEach(store.skins) { skin in
                        Text(skin.name + (Skin.builtIns.contains(skin) ? "" : " (yours)")).tag(skin)
                    }
                }
                .pickerStyle(.radioGroup)
                SkinSwatches(skin: store.current)
            } footer: {
                Text("Modern is a native Mac window where only the visualizer goes retro. Classic is a homage to Winamp 2.x.")
                    .foregroundStyle(.secondary)
            }
            Section("Your skins") {
                LabeledContent("Skins folder") {
                    HStack {
                        Button("Show in Finder") { reveal() }
                        Button("New from \(store.current.name)") { duplicate(store.current) }
                    }
                }
                Text("A skin is a JSON file with a name, a style (modern or classic) and colors written as #RRGGBB. Anything you leave out comes from the built-in of the same style. Changes load when you switch back to LullDeck.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ForEach(store.problems.sorted(by: { $0.key < $1.key }), id: \.key) { file, problem in
                    Label("\(file): \(problem)", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { store.rescan() }
    }

    private func reveal() {
        try? FileManager.default.createDirectory(at: AppPaths.userSkins, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([AppPaths.userSkins])
    }

    /// Writes a copy of a skin as a starting point, under a name that isn't taken.
    private func duplicate(_ skin: Skin) {
        var copy = skin
        var number = 1
        repeat {
            copy.name = "My \(skin.name)" + (number > 1 ? " \(number)" : "")
            number += 1
        } while model.skins.skins.contains { $0.name == copy.name }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let file = AppPaths.userSkins.appendingPathComponent(copy.name.replacingOccurrences(of: "/", with: "-") + ".json")
        do {
            try FileManager.default.createDirectory(at: AppPaths.userSkins, withIntermediateDirectories: true)
            try encoder.encode(copy).write(to: file)
            model.skins.rescan()
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch {
            model.perform { throw error }
        }
    }
}

/// The skin's colors as a row of chips.
private struct SkinSwatches: View {
    let skin: Skin

    var body: some View {
        let colors = skin.colors
        HStack(spacing: 6) {
            ForEach(Array([colors.background, colors.panel, colors.text, colors.secondaryText,
                           colors.accent, colors.lcdBackground, colors.lcdText].enumerated()), id: \.offset) { _, color in
                RoundedRectangle(cornerRadius: 3)
                    .fill(color.color)
                    .frame(width: 22, height: 22)
                    .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.separator) }
            }
        }
        .accessibilityHidden(true)
    }
}
