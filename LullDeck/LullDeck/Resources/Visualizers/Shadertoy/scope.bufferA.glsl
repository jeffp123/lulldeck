// Scope, Buffer A: draws the waveform trace and lets old traces fade like phosphor.
// iChannel0 = audio (row 1 is the waveform). iChannel1 = Buffer A (last frame).
// License: MIT (see LICENSE-SHADERS.txt in this folder).

float wave(float x)
{
    return (texture(iChannel0, vec2(x, 0.75)).r - 0.5) * 1.6 + 0.5;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord)
{
    vec2 uv = fragCoord / iResolution.xy;
    float persistence = texture(iChannel1, uv).r * 0.86;

    float px = 1.0 / iResolution.y;
    float dx = 1.0 / iResolution.x;
    float here = wave(uv.x);
    float left = wave(uv.x - dx);
    float right = wave(uv.x + dx);

    // Distance to the trace, using neighbours so steep edges stay connected.
    float lo = min(here, min(left, right)) - 1.5 * px;
    float hi = max(here, max(left, right)) + 1.5 * px;
    float d = uv.y < lo ? lo - uv.y : (uv.y > hi ? uv.y - hi : 0.0);
    float line = exp(-(d * d) / (px * px * 3.0));

    fragColor = vec4(max(persistence, line), 0.0, 0.0, 1.0);
}
