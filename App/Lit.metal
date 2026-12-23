// Morse's light, and the glass it rests in. App/Lit.swift says what each is for.
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// From one pixel to the next, under the notch and in every piece of glass.
constant float cell = 3;

static float lit_hash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float lit_noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3 - 2 * f);
    return mix(mix(lit_hash(i), lit_hash(i + float2(1, 0)), f.x),
               mix(lit_hash(i + float2(0, 1)), lit_hash(i + float2(1, 1)), f.x), f.y);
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

/// The grain: small round lamps that only show inside the light, a touch brighter than what's around them.
static float lit_grain(float2 p, float cell) {
    float2 g = fract(p / cell) - 0.5;
    return 1 - smoothstep(0.16, 0.38, length(g));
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

/// How bright the light behind the glass is at a point, and how far the point is from its edge.
static float2 lit_behind(float2 p, float2 size, float rise, float corner, float solid, float time, float since,
                        float voice, float4 mood) {
    float2 q = lit_out(p, size, rise, corner);
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
    float push = voice * mood.x, busy = saturate(mood.x + mood.y + mood.z + mood.w);
    float drift = lit_noise(float2(p.x * 0.009 + time * 0.10, p.y * 0.012 - time * 0.08));
    // Your voice spreads from the middle to both sides, slowly.
    float swell = lit_noise(float2(sqrt(p.x * p.x + 1600) * 0.011 - time * 0.22, time * 0.16));

    // Nearly even all the way round, and a little fuller under the middle. The taller the glass, the less gets to
    // the top: a pill is surrounded, and a full chat has as little up there as the notch.
    float height = saturate(p.y / max(1.0, size.y - corner * 0.3));
    float top = rise > 0 ? 0 : 1 - smoothstep(60.0, 360.0, size.y);
    float round = mix(smoothstep(0.0, 0.42, height), 1.0, top) * mix(0.66, 1.0, height);
    float middle = mood.y * 0.12 * sin(time * 1.6) * min(size.x, 380.0);
    float across = (p.x - middle) / (size.x * 0.42);
    float full = 0.74 + 0.26 * exp(-across * across);

    // The wave: a soft swell of light that opens from the middle to both sides, once.
    float along = saturate(since / 1.2);
    float front = (1 - pow(1 - along, 2.0)) * (size.x * 0.5 + 50);
    float wave = exp(-pow((abs(p.x) - front) / 50, 2)) * sin(along * 3.14159) * 0.10;

    // It falls away slowly outside.
    float reach = 1 + 0.35 * (drift - 0.5) + 0.22 * push * (0.6 + 0.8 * swell);
    float n = max(d, 0.0);
    // Rounded off at the edge, or it peaks there and draws a border.
    float m = sqrt(n * n + 100) - 10;
    float out = 0.55 * exp(-m / (15 * reach)) + 0.45 * exp(-m / (36 * reach));
    // Inside, it rests in the glass at the edge and thins out toward the black.
    float in = exp(min(d, 0.0) / 13) * lit_clear(p.y, solid, size.y);
    float fall = mix(in, out, smoothstep(-1.0, 1.0, d));

    float power = mix(0.21, 0.28, busy) + 0.05 * push * (0.6 + 0.8 * swell);
    return float2((power + wave) * full * round * fall, d);
}

/// The way out of the glass from a point.
static float2 lit_away(float2 p, float2 size, float rise, float corner) {
    float2 q = lit_out(p, size, rise, corner);
    float2 n = q.x > 0 && q.y > 0 ? normalize(q) : q.x > q.y ? float2(1, 0) : float2(0, 1);
    return float2(p.x < 0 ? -n.x : n.x, p.y < (size.y - rise) * 0.5 ? -n.y : n.y);
}

/// The light behind the notch or the pill: soft, and made of small pixels that thin out where it ends.
/// The bottom of it is glass. Nothing marks its edge but the pixels in it, which bend over the last
/// 16 points. The glass gathers light: a quarter more than there is around it.
/// `above`: how much of the room is over the glass. `mood`: listening, working, finished, trouble. `since`: seconds since what Morse is doing last changed.
[[stitchable]] half4 lit_glow(float2 position, half4 color, float2 room, float above, float2 size, float rise, float corner, float solid,
                             float time, float since, float voice, float4 mood, float lit) {
    // SwiftUI animates these with the notch's spring, which overshoots: past white is blue.
    mood = saturate(mood);
    voice = saturate(voice);
    float2 p = float2(position.x - room.x * 0.5, position.y - above);
    float2 here = lit_behind(p, size, rise, corner, solid, time, since, voice, mood);

    // Through the glass, things near its edge are pulled in from outside it.
    float clear = lit_clear(p.y, solid, size.y) * lit;
    float under = clear * (1 - smoothstep(-0.5, 0.5, here.y));
    float along = saturate(1 + here.y / 16);
    float2 seen = p + lit_away(p, size, rise, corner) * under * 16 * 0.32 * along * along * along;

    // One pixel: as bright as the light at its middle, bigger where there's more of it, each on its own slow breath.
    float2 id = floor(seen / cell), mid = (id + 0.5) * cell;
    float there = lit_behind(mid, size, rise, corner, solid, time, since, voice, mood).x;
    float own = lit_hash(id + 0.5), breath = 0.5 + 0.5 * sin(time * (0.5 + 0.9 * own) + own * 40);
    float half_ = cell * (mix(0.18, 0.31, smoothstep(0.02, 0.26, there)) + 0.04 * under);
    float2 box = abs(seen - mid) - (half_ - 0.5);
    float pixel = 1 - smoothstep(0.2, 0.8, length(max(box, 0.0)));
    pixel *= smoothstep(0.06 * own, 0.06 * own + 0.035, there) * (0.78 + 0.44 * breath * own);

    // Pixels cut by the edge would line up into a dashed one.
    pixel *= 1 - 0.85 * clear * exp(-pow((here.y + 1.0) / 2.6, 2));

    float heat = 1.02 * (0.62 * here.x + 1.35 * there * pixel) * lit;
    // Beside black, the light is shaded. Beside glass, it runs straight through.
    heat *= (1 + 0.25 * under) * mix(mix(0.55, 1.0, smoothstep(-1.0, 5.0, here.y)), 1.0, clear);
    // The room it's drawn in has edges. The light mustn't.
    heat *= smoothstep(0.0, 44.0, min(room.y - position.y, room.x * 0.5 - abs(p.x)));
    if (above > 0) heat *= smoothstep(0.0, 44.0, position.y);

    float3 rgb = lit_light(heat * 1.5, 0.45, mood) * (1 - exp(-1.9 * heat));
    rgb += (lit_hash(position + fract(time)) - 0.5) / 170.0 * smoothstep(0.0, 0.04, heat);
    rgb = saturate(rgb);
    float glow = saturate(0.94 * max(rgb.r, max(rgb.g, rgb.b)));
    return half4(half3(rgb), half(glow));
}

/// A small notch: nearly solid at the top, melting into clear glass at the bottom, with the same square
/// pixels in it. `there`: how much light has reached a point.
static float4 lit_glass(float2 p, float2 size, float power, float there, float4 mood) {
    float r = min(size.x, size.y) * 0.5;
    float2 q = abs(p) - (size * 0.5 - r), out = max(q, 0.0);
    float d = length(out) - r;
    // A dome: straight down through the middle, and more of what's outside the nearer the edge.
    // Past 0.6 the pixels blur into a texture.
    float bend = 0.5, along = saturate(1 + d / r);
    float2 seen = p + sign(p) * out / max(length(out), 0.001) * r * bend * along * along;
    float squeeze = 1 + 2 * bend * along;
    float2 mid = (floor(seen / cell) + 0.5) * cell, g = abs(seen - mid);

    float low = saturate(p.y / size.y + 0.5), clear = smoothstep(0.25, 1.0, low);
    // As under the notch: a soft light, and pixels that are bigger where there's more of it.
    float rise = smoothstep(0.30, 1.10, low), at = smoothstep(0.24, 1.0, low);
    float side = 1 - 0.35 * pow(abs(p.x) / (size.x * 0.5), 2.0);
    float half_ = cell * mix(0.16, 0.34, at), soft = 0.3 * squeeze;
    float pixel = (1 - smoothstep(half_ - soft, half_ + soft, max(g.x, g.y))) * smoothstep(0.02, 0.25, at);
    // Gone by the edge: cut by a curve, they'd make it jagged. The soft light goes on to it.
    pixel *= 1 - smoothstep(-3.2, -0.5, d);
    float heat = power * there * side * (0.03 + 0.38 * rise + 0.38 * at * pixel);
    float3 rgb = lit_light(heat * 1.15, 0.35, mood) * (1 - exp(-1.9 * heat));
    float glow = max(rgb.r, max(rgb.g, rgb.b)), tint = mix(0.09, 0.17, clear);
    rgb += float3(0.80, 0.88, 1.0) * tint * (1 - glow);
    return float4(rgb, glow + tint * (1 - glow));
}

/// A piece of it: a button, a badge or a bubble. `power`: how much light it holds. `fill`: how far along it the light has come.
[[stitchable]] half4 lit_piece(float2 position, half4 color, float2 size, float power, float fill, float4 mood) {
    float front = fill * (size.x + 40);
    float4 glass = lit_glass(position - size * 0.5, size, power, 1 - smoothstep(front - 40, front, position.x), mood);
    glass.rgb += (lit_hash(position) - 0.5) / 180.0;
    return half4(saturate(glass)) * color.a;
}

/// Morse, full of light: brightest low down like everything else, and never dark. His eyes are holes,
/// so they're the black behind him.
[[stitchable]] half4 lit_morse(float2 position, SwiftUI::Layer layer, float2 size, float2 head, float time,
                              float voice, float4 mood) {
    mood = saturate(mood);
    float2 p = position - size * 0.5;
    // The same slow sway as the light under the notch while he works, and the same swell with your voice.
    float2 q = float2(p.x / (head.x * 0.60) - 0.40 * mood.y * sin(time * 1.6), (p.y - head.y * 0.40) / (head.y * 0.75));
    float heat = 0.58 + (0.44 + 0.08 * voice * mood.x) * exp(-dot(q, q));
    float3 rgb = lit_light(heat, 0.35, mood) * (0.84 + 0.16 * smoothstep(0.58, 0.95, heat));
    rgb *= 0.965 + 0.07 * lit_grain(p, 2);
    return half4(half3(saturate(rgb)), 1) * layer.sample(position).a;
}
