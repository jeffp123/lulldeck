import Foundation

/// Turns a `VisualizerItem` into something the OpenGL view can draw.
protocol VisualizerEngine {
    func canRender(_ item: VisualizerItem) -> Bool
    /// Reads the item's files and returns a renderer; compiling happens later, on the GL context.
    func makeRenderer(for item: VisualizerItem, audio: AudioCapture) throws -> any LDRenderer
}

struct VisualizerLoadError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Shadertoy-style GLSL: Image plus an optional Buffer A.
struct ShadertoyEngine: VisualizerEngine {
    func canRender(_ item: VisualizerItem) -> Bool {
        if case .shadertoy = item.kind { true } else { false }
    }

    func makeRenderer(for item: VisualizerItem, audio: AudioCapture) throws -> any LDRenderer {
        guard case .shadertoy(let files) = item.kind else {
            throw VisualizerLoadError(message: "Not a Shadertoy visualizer.")
        }
        var sidecar = ShadertoySidecar()
        if let url = files.sidecar {
            do {
                sidecar = try ShadertoySidecar.decode(Data(contentsOf: url))
            } catch {
                throw VisualizerLoadError(message: "\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        let image = try read(files.image)
        let bufferA = try files.bufferA.map(read)
        return LDShadertoyRenderer(
            imageSource: ShadertoySource.assemble(image, pass: .image),
            imageChannels: sidecar.imageChannels.map(Self.number),
            bufferASource: bufferA.map { ShadertoySource.assemble($0, pass: .buffer) },
            bufferAChannels: sidecar.bufferAChannels.map(Self.number))
    }

    private func read(_ url: URL) throws -> String {
        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw VisualizerLoadError(message: "Couldn't read \(url.lastPathComponent).")
        }
    }

    private static func number(_ channel: ShadertoySidecar.Channel) -> NSNumber {
        let value: LDChannel = switch channel {
        case .audio: .audio
        case .bufferA: .bufferA
        case .none: .none
        }
        return NSNumber(value: value.rawValue)
    }
}

/// MilkDrop presets through libprojectM 4 (only offered when the library is installed).
struct MilkDropEngine: VisualizerEngine {
    static var isAvailable: Bool { LDProjectMRenderer.isAvailable }

    func canRender(_ item: VisualizerItem) -> Bool {
        item.isMilkDrop
    }

    func makeRenderer(for item: VisualizerItem, audio: AudioCapture) throws -> any LDRenderer {
        guard case .milkDrop(let preset, let folders) = item.kind else {
            throw VisualizerLoadError(message: "Not a MilkDrop preset.")
        }
        let renderer = LDProjectMRenderer(presetPath: preset.path, texturePaths: folders.map(\.path))
        let reader = audio.makePCMReader()
        renderer.pcmProvider = { destination, maxFrames in reader(destination, maxFrames) }
        return renderer
    }
}
