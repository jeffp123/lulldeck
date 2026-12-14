// Phosphor Bars, Buffer A: per-bar level and peak hold.
// iChannel0 = audio (512 x 2: row 0 spectrum, row 1 waveform). iChannel1 = Buffer A (last frame).
// Output per pixel column: r = peak, g = hold time left, b = current level.
// License: MIT (see LICENSE-SHADERS.txt in this folder).

const float BARS = 28.0;

float barLevel(float bar)
{
    // Log-ish spacing: low bars cover few FFT bins, high bars cover many.
    float x0 = pow(bar / BARS, 2.0) * 0.62 + 0.004;
    float x1 = pow((bar + 1.0) / BARS, 2.0) * 0.62 + 0.004;
    float sum = 0.0;
    for (int k = 0; k < 4; k++) {
        float x = mix(x0, x1, (float(k) + 0.5) / 4.0);
        sum += texture(iChannel0, vec2(x, 0.25)).r;
    }
    float level = sum / 4.0;
    // Lift the treble a little; music has far less energy up there.
    return clamp(level * (1.0 + 0.45 * bar / BARS), 0.0, 1.0);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord)
{
    vec2 uv = fragCoord / iResolution.xy;
    float bar = floor(uv.x * BARS);
    float level = barLevel(bar);

    vec4 previous = texture(iChannel1, vec2((bar + 0.5) / BARS, 0.5));
    float peak = previous.r;
    float hold = previous.g;

    if (level >= peak) {
        peak = level;
        hold = 0.45;                         // seconds the cap hangs before it falls
    } else if (hold > 0.0) {
        hold = max(hold - iTimeDelta, 0.0);
    } else {
        peak = max(peak - iTimeDelta * 0.55, level);
    }

    fragColor = vec4(peak, hold, level, 1.0);
}
