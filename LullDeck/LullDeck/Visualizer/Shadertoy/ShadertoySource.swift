import Foundation

/// Wraps a Shadertoy pass (`mainImage`) into a GLSL 4.10 core fragment shader (REFERENCE.md §4):
/// header, `#line 1`, the user's code, then a `main()`. Error line numbers match the user's file.
nonisolated enum ShadertoySource {
    enum Pass {
        /// The visible pass: alpha is forced to 1.
        case image
        /// An offscreen pass: alpha is kept.
        case buffer
    }

    static let header = """
        #version 410 core
        #define texture2D texture
        #define iGlobalTime iTime
        uniform vec3 iResolution;
        uniform float iTime;
        uniform float iTimeDelta;
        uniform int iFrame;
        uniform vec4 iMouse;
        uniform vec4 iDate;
        uniform float iSampleRate;
        uniform vec3 iChannelResolution[4];
        uniform float iChannelTime[4];
        uniform sampler2D iChannel0;
        uniform sampler2D iChannel1;
        uniform sampler2D iChannel2;
        uniform sampler2D iChannel3;
        uniform float iBass;
        uniform float iMid;
        uniform float iTreble;
        uniform float iLevelL;
        uniform float iLevelR;
        uniform float iBeat;
        out vec4 lullDeckFragColor;

        """

    static func assemble(_ code: String, pass: Pass) -> String {
        let output = switch pass {
        case .image: "lullDeckFragColor = vec4(color.rgb, 1.0);"
        case .buffer: "lullDeckFragColor = color;"
        }
        return header + "#line 1\n" + cleaned(code) + """

            void main() {
                vec4 color = vec4(0.0);
                mainImage(color, gl_FragCoord.xy);
                \(output)
            }

            """
    }

    /// Blanks out `#version` and `precision` lines (WebGL leftovers that GLSL 4.10 rejects or
    /// doesn't need), keeping the line count so error line numbers still match.
    static func cleaned(_ code: String) -> String {
        code.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> Substring in
                let trimmed = line.drop { $0 == " " || $0 == "\t" }
                if trimmed.hasPrefix("#version") { return "" }
                if trimmed.hasPrefix("precision "), trimmed.trimmingCharacters(in: .whitespaces).hasSuffix(";") {
                    return ""
                }
                return line
            }
            .joined(separator: "\n")
    }
}
