// Lava Lull, Buffer A: MilkDrop-style feedback.
// The last frame is zoomed, rotated and warped a little; a ring shaped by the spectrum is
// painted on top, so colour flows outward and pulses with the bass.
// iChannel0 = audio. iChannel1 = Buffer A (last frame). Runs on shadertoy.com unchanged.
// License: MIT (see LICENSE-SHADERS.txt in this folder).

void mainImage(out vec4 fragColor, in vec2 fragCoord)
{
    vec2 uv = fragCoord / iResolution.xy;
    float aspect = iResolution.x / iResolution.y;
    vec2 c = uv - 0.5;
    c.x *= aspect;

    float bass = texture(iChannel0, vec2(0.02, 0.25)).r;
    float t = iTime;

    float zoom = 0.985 - 0.025 * bass;
    float spin = 0.004 + 0.008 * sin(t * 0.3);
    mat2 rotate = mat2(cos(spin), -sin(spin), sin(spin), cos(spin));
    vec2 w = rotate * c * zoom;
    w += 0.004 * vec2(sin(c.y * 6.0 + t), cos(c.x * 6.0 - t * 1.3));
    w.x /= aspect;
    vec3 previous = texture(iChannel1, w + 0.5).rgb * 0.972;

    float r = length(c);
    float angle = atan(c.y, c.x);
    float s = texture(iChannel0, vec2(fract(angle / 6.28318 + 0.5) * 0.4 + 0.01, 0.25)).r;
    float ring = smoothstep(0.012, 0.0, abs(r - (0.10 + 0.28 * s)));
    vec3 hue = 0.5 + 0.5 * cos(6.28318 * (vec3(0.0, 0.33, 0.67) + t * 0.05 + r));

    vec3 col = previous + hue * ring * (0.5 + bass);
    fragColor = vec4(min(col, vec3(1.3)), 1.0);
}
