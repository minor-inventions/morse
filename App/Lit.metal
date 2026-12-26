// Morse's light, and the glass it rests in. App/Lit.swift says what each is for.
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float lit_hash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

/// One light for everything: white where it's hottest, cooling to silver. Color only means done or trouble.
static float3 lit_light(float heat, float drift, float4 mood) {
    float3 ice = float3(1.0, 1.0, 1.0), near = float3(0.93, 0.95, 0.98);
    float3 far = mix(float3(0.62, 0.65, 0.71), float3(0.66, 0.64, 0.71), smoothstep(0.30, 0.72, drift));
    ice = mix(mix(ice, float3(0.90, 1.0, 0.96), mood.z), float3(1.0, 0.95, 0.90), mood.w);
    near = mix(mix(near, float3(0.36, 0.92, 0.72), mood.z), float3(1.0, 0.62, 0.40), mood.w);
    far = mix(mix(far, float3(0.06, 0.60, 0.52), mood.z), float3(0.92, 0.28, 0.20), mood.w);
    return heat > 0.55 ? mix(near, ice, smoothstep(0.55, 1.05, heat)) : mix(far, near, smoothstep(0.06, 0.55, heat));
}

/// How far it has turned from black to glass at a height.
static float lit_clear(float y, float solid, float bottom) {
    return smoothstep(solid - 2, mix(solid, bottom, 0.75), y);
}

/// How far a point is out from the edges of the glass, from its corner's middle. The glass starts `rise` above zero:
/// far above for the notch, which has no top, and not at all for the pill.
static float2 lit_out(float2 p, float2 size, float rise, float corner) {
    float middle = (size.y - rise) * 0.5, tall = (size.y + rise) * 0.5;
    return float2(abs(p.x) - (size.x * 0.5 - corner), abs(p.y - middle) - (tall - corner));
}

/// How bright the light behind the glass is at a point, and how far the point is from its edge. It holds still:
/// only a voice and what Morse is doing change it.
static float2 lit_behind(float2 p, float2 size, float rise, float corner, float solid, float voice, float4 mood) {
    float2 q = lit_out(p, size, rise, corner);
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
    float push = voice * mood.x, busy = saturate(mood.x + mood.y + mood.z + mood.w);

    // Nearly even all the way round, and a little fuller under the middle. The taller the glass, the less gets to
    // the top: a pill is surrounded, and a full chat has as little up there as the notch.
    float height = saturate(p.y / max(1.0, size.y - corner * 0.3));
    float top = rise > 0 ? 0 : 1 - smoothstep(60.0, 360.0, size.y);
    float round = mix(smoothstep(0.0, 0.42, height), 1.0, top) * mix(0.66, 1.0, height);
    float across = p.x / (size.x * 0.42);
    float full = 0.74 + 0.26 * exp(-across * across);

    // It falls away slowly outside, and a voice carries it further.
    float reach = 1 + 0.22 * push;
    float n = max(d, 0.0);
    // Rounded off at the edge, or it peaks there and draws a border.
    float m = sqrt(n * n + 100) - 10;
    float out = 0.55 * exp(-m / (15 * reach)) + 0.45 * exp(-m / (26 * reach));
    // Inside, it rests in the glass at the edge and thins out toward the black. In a chat it rises further, up
    // behind the words you're writing, so they sit in the light.
    float chat = smoothstep(120.0, 260.0, size.y);
    float in = (exp(min(d, 0.0) / 13) + 0.8 * chat * exp(min(d, 0.0) / 40)) * lit_clear(p.y, solid, size.y);
    float fall = mix(in, out, smoothstep(-1.0, 1.0, d));

    float power = mix(0.21, 0.28, busy) + 0.05 * push;
    return float2(power * full * round * fall, d);
}

/// A still, even dither of a little under one step of 8-bit color, so a soft light on black doesn't band. It
/// stays put from frame to frame: grain that moves reads as noise.
static float lit_dither(float2 position) {
    return (lit_hash(position * 2) + lit_hash(position * 2 + 17.3) - 1) / 255.0;
}

/// The light behind the notch or the pill: a soft glow with still square pixels in it, brightest where it rests in
/// the clear glass at the bottom, falling away outside it. The glass gathers light: a quarter more than there is
/// around it. `above`: how much of the room is over the glass. `mood`: listening, working, finished, trouble.
/// `scale`: the screen's pixels per point.
[[stitchable]] half4 lit_glow(float2 position, half4 color, float2 room, float above, float2 size, float rise, float corner, float solid,
                             float voice, float4 mood, float lit, float scale) {
    // SwiftUI animates these with springs, which overshoot: past white is blue.
    mood = saturate(mood);
    voice = saturate(voice);
    float2 p = float2(position.x - room.x * 0.5, position.y - above);
    float2 here = lit_behind(p, size, rise, corner, solid, voice, mood);

    float clear = lit_clear(p.y, solid, size.y) * lit;
    float under = clear * (1 - smoothstep(-0.5, 0.5, here.y));
    // The pixels: a still grid laid on the screen's own pixels, so every dot is the same crisp square and nothing
    // shimmers as the light changes under it. Each dot shows the light at its middle and fades in with it, so none
    // pops at the edge.
    float cell = max(2.0, round(3.0 * scale));
    float2 pixel = position * scale, id = floor(pixel / cell), local = pixel - id * cell;
    float2 middle = (id + 0.5) * cell / scale;
    float2 there = lit_behind(float2(middle.x - room.x * 0.5, middle.y - above), size, rise, corner, solid, voice, mood);
    float edge = round(cell * 0.5);
    float square = local.x < edge && local.y < edge ? 1.0 : 0.0;
    // A meter: rings of dots light outward from the glass, a ring every 3 pt, as far as the voice carries. At rest
    // and while working they hold still a few rings out. The edge of the lit rings is soft, so it moves smoothly.
    float ring = max(there.y, 0.0) / 3.0;
    float reach = 3 + 1.5 * mood.y + 16 * mood.x * voice + 3 * (mood.z + mood.w);
    float meter = smoothstep(reach + 2.5, reach - 2.5, ring);
    // The pixels live only outside the glass: inside, the glass holds a clean, smooth light. They fade in over the
    // first 10 pt, so the smooth light dissolves into them instead of meeting a first row of dots that reads as a
    // border, and they wrap a corner as evenly as a side.
    float outside = smoothstep(1.0, 10.0, there.y);
    // On tall glass they gather low, where the light rests, instead of climbing the sides like a frame.
    float tall = smoothstep(120.0, 260.0, size.y);
    float low = smoothstep(0.4, 0.95, (middle.y - above) / size.y);
    float dots = square * outside * mix(1.0, low, tall) * smoothstep(0.0, 0.05, there.x);
    float shine = dots * (0.94 + 0.12 * lit_hash(id + 0.5));
    float smooth = mix(1.17, 0.95, smoothstep(0.0, 4.0, here.y));
    // Beyond the meter's reach they're faint, so at rest they hug the glass and cover little of what's behind.
    float heat = (smooth * here.x + there.x * shine * (0.12 + 1.3 * meter)) * lit;
    // Beside black, the light is shaded. Beside glass, it runs straight through.
    heat *= (1 + 0.25 * under) * mix(mix(0.55, 1.0, smoothstep(-1.0, 5.0, here.y)), 1.0, clear);
    // The room it's drawn in has edges. The light mustn't.
    float edges = smoothstep(0.0, 44.0, min(room.y - position.y, room.x * 0.5 - abs(p.x)));
    if (above > 0) edges *= smoothstep(0.0, 44.0, position.y);
    heat *= edges;

    float3 rgb = lit_light(heat * 1.5, 0.45, mood) * (1 - exp(-1.9 * heat));
    float glow = 0.94 * max(rgb.r, max(rgb.g, rgb.b));
    // A soft shadow a little below the glass. Over a light app, where white light can't show, it lifts the glass off
    // the page; over a dark one it disappears and the light carries it.
    // It starts right at the edge, so no strip of bare page shows between the glass and its shadow.
    float2 low_q = lit_out(p - float2(0, 2), size, rise, corner);
    float below = length(max(low_q, 0.0)) + min(max(low_q.x, low_q.y), 0.0) - corner;
    float shade = 0.24 * exp(-max(below, 0.0) / 14) * smoothstep(-0.5, 0.5, here.y) * edges * lit;
    // Each pixel is an LED: a little dark housing under its light. Over a dark app the light wins and the pixel is
    // bright; over a light one, where white light can't show, the housing does, so the pattern and the meter read the
    // same way on both instead of turning into pale holes in the shadow.
    shade += 0.30 * dots * (0.25 + 0.75 * meter) * edges * lit;
    glow += saturate(shade) * (1 - glow);
    // Dithered together, or the edge of the glow bands where only one of them steps.
    float grain = lit_dither(position) * smoothstep(0.0, 0.02, heat);
    return half4(half3(saturate(rgb + grain)), half(saturate(glow + grain)));
}

/// A small notch: nearly solid at the top, melting into clear glass at the bottom, with the same soft light in
/// it. `there`: how much light has reached a point.
static float4 lit_glass(float2 p, float2 size, float power, float there, float4 mood) {
    float r = min(size.x, size.y) * 0.5;
    float2 q = abs(p) - (size * 0.5 - r);
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;

    float low = saturate(p.y / size.y + 0.5), clear = smoothstep(0.25, 1.0, low);
    // As under the notch: a soft light that gathers low down and in the rim of clear glass.
    float rise = smoothstep(0.30, 1.10, low), at = smoothstep(0.24, 1.0, low);
    float side = 1 - 0.35 * pow(abs(p.x) / (size.x * 0.5), 2.0);
    float rim = exp(min(d, 0.0) / 4) * at;
    float heat = power * there * side * (0.03 + 0.38 * rise + 0.22 * at * at + 0.12 * rim);
    float3 rgb = lit_light(heat * 1.15, 0.35, mood) * (1 - exp(-1.9 * heat));
    float glow = max(rgb.r, max(rgb.g, rgb.b)), tint = mix(0.09, 0.17, clear);
    rgb += float3(0.80, 0.88, 1.0) * tint * (1 - glow);
    return float4(rgb, glow + tint * (1 - glow));
}

/// A piece of it: a button, a badge or a bubble. `power`: how much light it holds. `fill`: how far along it the light has come.
[[stitchable]] half4 lit_piece(float2 position, half4 color, float2 size, float power, float fill, float4 mood) {
    float front = fill * (size.x + 40);
    float4 glass = lit_glass(position - size * 0.5, size, power, 1 - smoothstep(front - 40, front, position.x), mood);
    glass += lit_dither(position);
    return half4(saturate(glass)) * color.a;
}

/// Morse, full of light: brightest low down like everything else, and never dark. His eyes are holes,
/// so they're the black behind him. He holds still, like the light around him.
[[stitchable]] half4 lit_morse(float2 position, SwiftUI::Layer layer, float2 size, float2 head, float4 mood) {
    mood = saturate(mood);
    float2 p = position - size * 0.5;
    float2 q = float2(p.x / (head.x * 0.60), (p.y - head.y * 0.40) / (head.y * 0.75));
    float heat = 0.58 + 0.44 * exp(-dot(q, q));
    float3 rgb = lit_light(heat, 0.35, mood) * (0.84 + 0.16 * smoothstep(0.58, 0.95, heat));
    return half4(half3(saturate(rgb)), 1) * layer.sample(position).a;
}
