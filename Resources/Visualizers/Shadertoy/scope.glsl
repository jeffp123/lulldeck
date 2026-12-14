// Scope: a LullDeck built-in visualizer.
// A glowing green oscilloscope trace on a graticule, with phosphor persistence.
// Image pass. iChannel0 = Buffer A (the trace, see scope.bufferA.glsl).
// License: MIT (see LICENSE-SHADERS.txt in this folder).

void mainImage(out vec4 fragColor, in vec2 fragCoord)
{
    vec2 uv = fragCoord / iResolution.xy;
    vec2 px = 1.0 / iResolution.xy;

    float trace = texture(iChannel0, uv).r;
    float glow = texture(iChannel0, uv + vec2(0.0, 2.0 * px.y)).r
               + texture(iChannel0, uv - vec2(0.0, 2.0 * px.y)).r
               + texture(iChannel0, uv + vec2(2.0 * px.x, 0.0)).r
               + texture(iChannel0, uv - vec2(2.0 * px.x, 0.0)).r;

    vec3 background = vec3(0.02, 0.06, 0.035);
    vec2 cell = abs(fract(uv * vec2(10.0, 8.0)) - 0.5);
    float grid = (step(0.485, cell.x) + step(0.485, cell.y)) * 0.06;

    vec3 col = background
             + vec3(0.10, 0.50, 0.25) * grid
             + vec3(0.45, 1.00, 0.65) * trace
             + vec3(0.15, 0.60, 0.30) * glow * 0.12;

    // Rounded CRT vignette.
    float vignette = smoothstep(1.15, 0.35, length(uv - 0.5));
    fragColor = vec4(col * vignette, 1.0);
}
