import SwiftUI

/// The Classic visualizer window: the current visualizer, big, with its name in LCD type.
struct ClassicVisualizerPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.skin) private var skin

    var body: some View {
        let visualizers = model.visualizers
        ClassicPanel(title: title(visualizers.current)) {
            VisualizerSurface(model: visualizers, cyclesOnClick: true, reportsErrors: true)
                .overlay(alignment: .bottomLeading) {
                    if let current = visualizers.current {
                        Text("preset: \(current.title) · click to cycle")
                            .font(.lcd(skin, size: 13))
                            .foregroundStyle(.white.opacity(0.8))
                            .shadow(color: .black, radius: 2)
                            .padding(10)
                            .allowsHitTesting(false)
                    }
                }
                .background(Color.black)
                .padding(8)
        }
    }

    private func title(_ item: VisualizerItem?) -> String {
        guard let item else { return "LULLDECK VIS" }
        return item.isMilkDrop ? "LULLDECK VIS · MILKDROP" : "LULLDECK VIS · SHADERTOY"
    }
}
