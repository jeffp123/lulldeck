// Lava Lull: a LullDeck built-in visualizer.
// Image pass: tone-maps the feedback buffer and adds a soft vignette.
// iChannel0 = Buffer A (see lava-lull.bufferA.glsl).
// License: MIT (see LICENSE-SHADERS.txt in this folder).

void mainImage(out vec4 fragColor, in vec2 fragCoord)
{
    vec2 uv = fragCoord / iResolution.xy;
    vec3 c = texture(iChannel0, uv).rgb;
    c = c / (1.0 + c * 0.4);
    float vignette = smoothstep(1.2, 0.3, length(uv - 0.5));
    fragColor = vec4(pow(c, vec3(0.9)) * vignette, 1.0);
}
