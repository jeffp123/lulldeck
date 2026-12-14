// Phosphor Bars: a LullDeck built-in visualizer.
// Segmented spectrum bars, green to amber to red, with peak caps that hang and fall.
// Image pass. iChannel0 = Buffer A (levels and peaks, see phosphor-bars.bufferA.glsl).
// License: MIT (see LICENSE-SHADERS.txt in this folder).

const float BARS = 28.0;
const float SEGMENTS = 24.0;

void mainImage(out vec4 fragColor, in vec2 fragCoord)
{
    vec2 uv = fragCoord / iResolution.xy;
    vec3 background = vec3(0.035, 0.035, 0.045);

    float bar = floor(uv.x * BARS);
    float inBarX = fract(uv.x * BARS);
    vec4 state = texture(iChannel0, vec2((bar + 0.5) / BARS, 0.5));
    float level = clamp(state.b, 0.0, 1.0);
    float peak = clamp(state.r, 0.0, 1.0);

    float segment = floor(uv.y * SEGMENTS);
    float inSegY = fract(uv.y * SEGMENTS);
    bool insideBar = inBarX > 0.12 && inBarX < 0.88;
    bool insideSegment = inSegY > 0.2;

    vec3 green = vec3(0.27, 0.88, 0.54);
    vec3 amber = vec3(0.95, 0.79, 0.30);
    vec3 red = vec3(1.00, 0.36, 0.33);
    vec3 color = mix(green, amber, smoothstep(0.45, 0.72, uv.y));
    color = mix(color, red, smoothstep(0.78, 0.92, uv.y));

    vec3 col = background;
    if (insideBar && insideSegment) {
        float lit = step(uv.y, level);
        col = mix(background + color * 0.07, color, lit);
        if (segment == floor(peak * SEGMENTS) && peak > 0.03) {
            col = vec3(0.93);
        }
    }

    // A faint scanline, like an old LED panel behind glass.
    col *= 0.93 + 0.07 * sin(fragCoord.y * 3.14159);
    fragColor = vec4(col, 1.0);
}
