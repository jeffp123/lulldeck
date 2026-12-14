// Twin VU: a LullDeck built-in visualizer.
// Two analog VU meters on cream dials with a red zone past 0 dB.
// Uses LullDeck's extra uniforms iLevelL and iLevelR (VU ballistics are done in the app,
// about 300 ms). On shadertoy.com those don't exist, so it falls back to the waveform.
// iChannel0 = audio. License: MIT (see LICENSE-SHADERS.txt in this folder).

float segmentDistance(vec2 p, vec2 a, vec2 b)
{
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

vec3 meter(vec2 p, float level, float aa)
{
    vec3 face = vec3(0.94, 0.89, 0.77);
    vec3 ink = vec3(0.23, 0.18, 0.13);
    vec3 col = face;

    vec2 pivot = vec2(0.0, -0.2);
    vec2 q = p - pivot;
    float r = length(q);
    float angle = atan(q.x, q.y);              // 0 points straight up
    float sweep = 0.8;                         // radians each side of centre
    float onScale = step(abs(angle), sweep);

    // Scale arc and red zone.
    col = mix(col, ink, (1.0 - smoothstep(0.0, aa * 2.0, abs(r - 0.95))) * onScale);
    float red = step(0.42, angle) * step(angle, sweep) * (1.0 - smoothstep(0.0, aa * 2.0, abs(r - 1.0) - 0.025));
    col = mix(col, vec3(0.78, 0.21, 0.17), red);

    // Eleven ticks.
    float t = (angle + sweep) / (2.0 * sweep) * 10.0;
    float tickDist = abs(t - floor(t + 0.5)) * (2.0 * sweep / 10.0) * r;
    float tick = (1.0 - smoothstep(aa, aa * 2.0, tickDist)) * step(0.88, r) * step(r, 0.95) * onScale;
    col = mix(col, ink, tick);

    // Needle and its hub.
    float a = mix(-sweep, sweep, clamp(level, 0.0, 1.0));
    vec2 tip = pivot + 1.02 * vec2(sin(a), cos(a));
    float needle = segmentDistance(p, pivot, tip);
    col = mix(col, vec3(0.08), 1.0 - smoothstep(aa * 0.8, aa * 2.0, needle));
    col = mix(col, vec3(0.08), 1.0 - smoothstep(0.06, 0.06 + aa, length(p - pivot)));
    return col;
}

float waveformLevel()
{
    float sum = 0.0;
    for (int i = 0; i < 32; i++) {
        float v = texture(iChannel0, vec2((float(i) + 0.5) / 32.0, 0.75)).r - 0.5;
        sum += v * v;
    }
    float rms = sqrt(sum / 32.0) * 2.0;
    return clamp((20.0 * log(max(rms, 1e-4)) / log(10.0) + 40.0) / 43.0, 0.0, 1.0);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord)
{
    vec2 uv = fragCoord / iResolution.xy;
    float aspect = iResolution.x / iResolution.y;
    vec3 col = vec3(0.10, 0.09, 0.07);

    bool rightSide = uv.x >= 0.5;
    float levelL = iLevelL;
    float levelR = iLevelR;
    if (levelL <= 0.0 && levelR <= 0.0) { levelL = waveformLevel(); levelR = levelL; }

    // Each meter lives in its half; coordinates in units of the window height.
    vec2 local = vec2((fract(uv.x * 2.0) - 0.5) * aspect * 0.5, uv.y - 0.5);
    float scale = min(aspect * 0.5 / 1.25, 1.0 / 1.45);
    vec2 p = local / scale + vec2(0.0, 0.45);
    float aa = 1.5 / (iResolution.y * scale);

    bool inFace = abs(p.x) < 1.12 && p.y > -0.32 && p.y < 1.1;
    if (inFace) col = meter(p, rightSide ? levelR : levelL, aa);

    fragColor = vec4(col, 1.0);
}
