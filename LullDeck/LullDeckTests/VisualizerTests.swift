import Foundation
import OpenGL
import Testing
@testable import LullDeck

@Suite("Shadertoy sidecar and source")
struct ShadertoySourceTests {
    @Test func sidecarReadsPassesAndChannels() throws {
        let json = """
            {"title": "Phosphor Bars", "author": "LullDeck", "license": "MIT",
             "bufferA": {"file": "phosphor-bars.bufferA.glsl", "channels": ["audio", "bufferA"]},
             "image": {"channels": ["bufferA"]}}
            """
        let sidecar = try ShadertoySidecar.decode(Data(json.utf8))
        #expect(sidecar.title == "Phosphor Bars")
        #expect(sidecar.bufferA?.file == "phosphor-bars.bufferA.glsl")
        #expect(sidecar.imageChannels == [.bufferA, .none, .none, .none])
        #expect(sidecar.bufferAChannels == [.audio, .bufferA, .none, .none])
    }

    @Test func sidecarDefaults() throws {
        let sidecar = try ShadertoySidecar.decode(Data("{}".utf8))
        #expect(sidecar.imageChannels == [.audio, .none, .none, .none])
        #expect(sidecar.bufferAChannels == [.audio, .bufferA, .none, .none])
        #expect(ShadertoySidecar().imageChannels.first == .audio)
    }

    @Test func sidecarKeepsOnlyFourChannels() throws {
        let sidecar = try ShadertoySidecar.decode(Data(#"{"image": {"channels": ["none", "none", "none", "none", "audio"]}}"#.utf8))
        #expect(sidecar.imageChannels == [.none, .none, .none, .none])
    }

    @Test func sidecarRejectsUnknownChannels() {
        #expect(throws: (any Error).self) {
            try ShadertoySidecar.decode(Data(#"{"image": {"channels": ["keyboard"]}}"#.utf8))
        }
    }

    @Test func assemblyPutsUserCodeAtLineOne() {
        let code = "void mainImage(out vec4 c, in vec2 p) { c = vec4(1.0); }"
        let source = ShadertoySource.assemble(code, pass: .image)
        #expect(source.hasPrefix("#version 410 core\n"))
        #expect(source.contains("#line 1\n" + code + "\n"))
        #expect(source.contains("uniform float iLevelL;"))
        #expect(source.contains("lullDeckFragColor = vec4(color.rgb, 1.0);"))
        #expect(ShadertoySource.assemble(code, pass: .buffer).contains("lullDeckFragColor = color;"))
    }

    @Test func webGLLeftoversAreBlankedKeepingLines() {
        let code = "#version 300 es\nprecision highp float;\n  precision mediump int ;\nfloat x;"
        let cleaned = ShadertoySource.cleaned(code)
        #expect(cleaned == "\n\n\nfloat x;")
        #expect(ShadertoySource.cleaned("// precision matters\nfloat precision_ = 1.0;") == "// precision matters\nfloat precision_ = 1.0;")
    }
}

@Suite("Visualizer catalog")
struct VisualizerCatalogTests {
    private func makeFolder(_ files: [String: String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        for (name, text) in files {
            let url = folder.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        return folder
    }

    @Test func findsShadersAndTheirPasses() throws {
        let folder = try makeFolder([
            "soft-glow.glsl": "",
            "soft-glow.bufferA.glsl": "",
            "plain.glsl": "",
            "named.glsl": "",
            "named.json": #"{"title": "A Named One", "bufferA": {"file": "extra.glsl"}}"#,
            "extra.glsl": "",
            "shared.common.glsl": "",
            "notes.txt": "",
        ])
        defer { try? FileManager.default.removeItem(at: folder) }
        let items = VisualizerCatalog.shadertoy(in: folder, origin: .user)
        #expect(items.map(\.title) == ["A Named One", "Extra", "Plain", "Soft Glow"])
        let glow = try #require(items.first { $0.title == "Soft Glow" })
        guard case .shadertoy(let files) = glow.kind else {
            Issue.record("not a shader")
            return
        }
        #expect(files.bufferA?.lastPathComponent == "soft-glow.bufferA.glsl")
        #expect(files.sidecar == nil)
        #expect(glow.id == "shadertoy/user/soft-glow")
        let named = try #require(items.first { $0.title == "A Named One" })
        guard case .shadertoy(let namedFiles) = named.kind else { return }
        #expect(namedFiles.bufferA?.lastPathComponent == "extra.glsl")
    }

    @Test func findsPresetsInSubfolders() throws {
        let folder = try makeFolder(["Pack/Someone - Slow Tide.milk": "", "Loose.milk": "", "readme.txt": ""])
        defer { try? FileManager.default.removeItem(at: folder) }
        let items = VisualizerCatalog.milkDrop(in: folder, origin: .user, textureRoots: [])
        #expect(items.map(\.title) == ["Loose", "Slow Tide"])
        #expect(items.last?.author == "Someone")
        #expect(items.last?.id == "milkdrop/user/Pack/Someone - Slow Tide.milk")
    }

    @Test func titlesFromFileNames() {
        #expect(VisualizerCatalog.title(fromStem: "phosphor-bars") == "Phosphor Bars")
        #expect(VisualizerCatalog.title(fromStem: "twin_vu") == "Twin Vu")
        #expect(VisualizerCatalog.splitAuthor("M0Rf30 - Nebula Forge").author == "M0Rf30")
        #expect(VisualizerCatalog.splitAuthor("No Author").author == nil)
    }

    @Test func bundledShadersComeInOrder() throws {
        let folder = try #require(VisualizerCatalog.bundledShadertoy)
        let items = VisualizerCatalog.shadertoy(in: folder, origin: .bundled)
        #expect(items.map(\.title) == ["Phosphor Bars", "Scope", "Twin VU", "Lava Lull"])
        let presets = VisualizerCatalog.milkDrop(in: try #require(VisualizerCatalog.bundledMilkDrop),
                                                 origin: .bundled, textureRoots: [])
        #expect(presets.count == 9)
    }
}

@Suite("Audio analysis")
struct AudioAnalyzerTests {
    private static let size = AudioAnalyzer.fftSize

    /// A sine exactly on FFT bin `bin`.
    private func sine(bin: Int, amplitude: Float) -> [Float] {
        (0..<Self.size).map { amplitude * sin(2 * .pi * Float(bin) * Float($0) / Float(Self.size)) }
    }

    private func run(_ analyzer: AudioAnalyzer, left: [Float], right: [Float]? = nil, frames: Int = 60) -> AudioFrame {
        var frame = AudioFrame()
        for index in 0..<frames {
            frame = analyzer.analyze(left: left, right: right ?? left, sampleRate: 48_000, at: Double(index) / 60)
        }
        return frame
    }

    @Test func loudSineFillsItsBin() {
        let analyzer = AudioAnalyzer()
        analyzer.automaticGain = false
        let frame = run(analyzer, left: sine(bin: 40, amplitude: 0.5))
        // |X| / N with a Blackman window is 0.21 * 0.5, about -19.6 dB: above the -30 dB ceiling.
        #expect(frame.spectrum[40] == 255)
        #expect(frame.spectrum[100] < 60)
        #expect(frame.spectrum[5] < 60)
    }

    @Test func quietSineMapsOntoTheDecibelRange() {
        let analyzer = AudioAnalyzer()
        analyzer.automaticGain = false
        let frame = run(analyzer, left: sine(bin: 40, amplitude: 0.01), frames: 120)
        // 0.0021 is about -53.6 dB → (100 - 53.6) / 70 * 255 ≈ 169.
        #expect((166...172).contains(Int(frame.spectrum[40])))
    }

    @Test func smoothingRisesGradually() {
        let analyzer = AudioAnalyzer()
        analyzer.automaticGain = false
        let first = run(analyzer, left: sine(bin: 40, amplitude: 0.01), frames: 1)
        // After one frame the smoothed magnitude is 0.2 of the target: 14 dB lower.
        #expect(first.spectrum[40] < 130)
    }

    @Test func silenceIsFlat() {
        let analyzer = AudioAnalyzer()
        let frame = run(analyzer, left: [Float](repeating: 0, count: Self.size), frames: 5)
        #expect(frame.spectrum.allSatisfy { $0 == 0 })
        #expect(frame.waveform.allSatisfy { $0 == 128 })
        #expect(frame.levelLeft == 0)
        #expect(frame.beat == 0)
    }

    @Test func waveformBytes() {
        let analyzer = AudioAnalyzer()
        analyzer.automaticGain = false
        var samples = [Float](repeating: 0.5, count: Self.size)
        samples[Self.size - 1] = -1
        let frame = run(analyzer, left: samples, frames: 1)
        #expect(frame.waveform[0] == 192)
        #expect(frame.waveform[511] == 0)
    }

    @Test func vuFollowsEachChannel() {
        let analyzer = AudioAnalyzer()
        analyzer.automaticGain = false
        let loud = sine(bin: 40, amplitude: 1)
        let quiet = sine(bin: 40, amplitude: 0.01)
        let frame = run(analyzer, left: loud, right: quiet, frames: 120)
        // Full-scale sine: RMS 0.707 = -3 dB → (−3 + 40) / 43 ≈ 0.86. −43 dB is at the bottom.
        #expect(abs(frame.levelLeft - 0.86) < 0.02)
        #expect(frame.levelRight < 0.01)
    }

    @Test func automaticGainLiftsQuietSources() {
        let analyzer = AudioAnalyzer()
        let quiet = sine(bin: 40, amplitude: 0.004)
        var frame = AudioFrame()
        for index in 0..<600 {
            frame = analyzer.analyze(left: quiet, right: quiet, sampleRate: 48_000, at: Double(index) / 30)
        }
        // RMS 0.0028 wants ×70 to reach 0.2; after 20 s the gain has glided most of the way.
        #expect(analyzer.gain > 50)
        #expect(frame.levelLeft > 0.6)
    }

    @Test func automaticGainLeavesSilenceAlone() {
        let analyzer = AudioAnalyzer()
        _ = run(analyzer, left: [Float](repeating: 0, count: Self.size), frames: 300)
        #expect(analyzer.gain == 1)
    }
}

@Suite("Sample ring")
struct SampleRingTests {
    @Test func latestIsZeroFilledAtFirst() {
        let ring = SampleRing(capacityFrames: 8)
        let input: [Float] = [1, -1, 2, -2]
        input.withUnsafeBufferPointer { ring.writeInterleaved($0.baseAddress!, frames: 2, channels: 2) }
        var left = [Float](repeating: 9, count: 4)
        var right = [Float](repeating: 9, count: 4)
        let end = ring.copyLatest(4, left: &left, right: &right)
        #expect(end == 2)
        #expect(left == [0, 0, 1, 2])
        #expect(right == [0, 0, -1, -2])
    }

    @Test func wrapsAroundAndKeepsTheNewest() {
        let ring = SampleRing(capacityFrames: 4)
        let mono: [Float] = [1, 2, 3, 4, 5, 6]
        mono.withUnsafeBufferPointer { ring.writePlanar(left: $0.baseAddress!, right: nil, frames: 6) }
        var left = [Float](repeating: 0, count: 3)
        var right = [Float](repeating: 0, count: 3)
        ring.copyLatest(3, left: &left, right: &right)
        #expect(left == [4, 5, 6])
        #expect(right == [4, 5, 6])
    }

    @Test func readHandsOutEachFrameOnce() {
        let ring = SampleRing(capacityFrames: 16)
        let first: [Float] = [1, 10, 2, 20, 3, 30]
        first.withUnsafeBufferPointer { ring.writeInterleaved($0.baseAddress!, frames: 3, channels: 2) }
        var out = [Float](repeating: 0, count: 32)
        var result = ring.read(after: 0, maxFrames: 16, into: &out)
        #expect(result.frames == 3)
        #expect(Array(out.prefix(6)) == first)
        result = ring.read(after: result.position, maxFrames: 16, into: &out)
        #expect(result.frames == 0)

        let more: [Float] = [4, 40, 5, 50, 6, 60]
        more.withUnsafeBufferPointer { ring.writeInterleaved($0.baseAddress!, frames: 3, channels: 2) }
        // Asking for fewer than are waiting keeps the newest.
        result = ring.read(after: result.position, maxFrames: 2, into: &out)
        #expect(result.frames == 2)
        #expect(Array(out.prefix(4)) == [5, 50, 6, 60])
        #expect(result.position == 6)
    }

    @Test func monoInputFillsBothChannels() {
        let ring = SampleRing(capacityFrames: 4)
        let mono: [Float] = [0.25, 0.5]
        mono.withUnsafeBufferPointer { ring.writeInterleaved($0.baseAddress!, frames: 2, channels: 1) }
        var left = [Float](repeating: 0, count: 2)
        var right = [Float](repeating: 0, count: 2)
        ring.copyLatest(2, left: &left, right: &right)
        #expect(right == [0.25, 0.5])
    }
}

/// A headless OpenGL 4.1 core context, current on this thread while it lives.
final class OffscreenGL {
    private var context: CGLContextObj?

    init?() {
        let attributes: [CGLPixelFormatAttribute] = [
            kCGLPFAOpenGLProfile, CGLPixelFormatAttribute(UInt32(kCGLOGLPVersion_GL4_Core.rawValue)),
            kCGLPFAAccelerated, CGLPixelFormatAttribute(0),
        ]
        var format: CGLPixelFormatObj?
        var count: GLint = 0
        guard CGLChoosePixelFormat(attributes, &format, &count) == kCGLNoError, let format else { return nil }
        defer { CGLReleasePixelFormat(format) }
        guard CGLCreateContext(format, nil, &context) == kCGLNoError, let context else { return nil }
        CGLSetCurrentContext(context)
    }

    deinit {
        CGLSetCurrentContext(nil)
        if let context { CGLReleaseContext(context) }
    }
}

@Suite("Shader compilation", .serialized)
@MainActor
struct ShaderCompileTests {
    @Test func bundledShadersCompile() throws {
        let context = try #require(OffscreenGL())
        defer { withExtendedLifetime(context) {} }
        let audio = AudioCapture(playerPID: { nil }, isPlaying: { false })
        let items = VisualizerCatalog.shadertoy(in: try #require(VisualizerCatalog.bundledShadertoy), origin: .bundled)
        #expect(items.count == 4)
        for item in items {
            let renderer = try ShadertoyEngine().makeRenderer(for: item, audio: audio)
            let compiled = renderer.prepare()
            #expect(compiled, "\(item.title): \(renderer.errorMessage ?? "")")
            renderer.teardown()
        }
    }

    @Test func compileErrorsPointAtTheUsersLine() throws {
        let context = try #require(OffscreenGL())
        defer { withExtendedLifetime(context) {} }
        let code = "void mainImage(out vec4 c, in vec2 p)\n{\n    c = vec4(oops);\n}\n"
        let renderer = LDShadertoyRenderer(imageSource: ShadertoySource.assemble(code, pass: .image),
                                           imageChannels: [1], bufferASource: nil, bufferAChannels: [])
        #expect(!renderer.prepare())
        let message = try #require(renderer.errorMessage)
        #expect(message.contains(":3:"), "\(message)")
        renderer.teardown()
    }
}
