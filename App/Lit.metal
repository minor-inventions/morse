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
    // Inside, it rests in the glass at the edge and thins out toward the black.
    float in = exp(min(d, 0.0) / 13) * lit_clear(p.y, solid, size.y);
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

/// How much light is left at a height: all of it at the bottom, none by the camera.
static float lit_climb(float y, float height, float taper) {
    return mix(1.0, smoothstep(0.15, 0.95, y / max(1.0, height)), taper);
}

/// The pixels under melting glass, the light with them, and the dark that shows both over a light page. A dot's red,
/// green and blue are the same dot, pulled apart by how loud it was when the sound there left the glass.
/// `strength`: how much light a voice brings out. `dim`: how much the page darkens under the dots, in the glass.
/// `veil`: and just past its edge. `taper`: how much it all thins out going up the sides, as `MeltingEdge` does to the glass.
/// `rest`: how bright they are in a pause.
/// `tune`: the split, the ripple, how far out they get, and the dark behind each. `heard`: the voice, newest first,
/// every 25 ms.
[[stitchable]] half4 lit_pixels(float2 position, half4 color, float2 room, float2 size, float rise, float corner, float solid,
                               float voice, float4 mood, float lit, float scale, float4 tune, float taper, float strength, float dim, float veil, float rest, device const float *heard, int count) {
    mood = saturate(mood);
    voice = saturate(voice);
    float2 p = float2(position.x - room.x * 0.5, position.y);
    float2 here = lit_behind(p, size, rise, corner, solid, voice, mood);
    float d = here.y, inside = 1 - smoothstep(-0.5, 0.5, d);

    // A sound is as far out as it is old: 130 points a second.
    float age = clamp(max(d + 30, 0.0) / 130 / 0.025, 0.0, float(count - 1));
    int i = int(age);
    float loud = mix(heard[i], heard[min(i + 1, count - 1)], age - i);
    float2 way = normalize((p - float2(0, solid * 0.5)) * float2(1, 1.5) + 0.001);

    // On the screen's own pixels, so every still dot is the same square.
    float cell = max(2.0, round(3 * scale)) / scale;
    // As in a lens, color shows at the edge: in the glass the dots stay nearly white. And only a loud sound has much.
    float split = tune.x * mix(0.25, 1.0, smoothstep(-9.0, 1.0, d)) * mix(0.5, 1.0, loud);
    float3 dots = 0;
    float dark = 0;
    for (int c = 0; c < 3; c++) {
        float k = float(c) - 1;
        float2 q = position - way * loud * (tune.y - split * k)
            - float2(0, 1) * loud * tune.y * 0.7 * sin(p.x * 0.09);
        float2 middle = (floor(q / cell) + 0.5) * cell, off = abs(q - middle);
        float2 m = float2(middle.x - room.x * 0.5, middle.y), e = lit_out(m, size, rise, corner);
        float out = max(length(max(e, 0.0)) + min(max(e.x, e.y), 0.0) - corner, 0.0);
        // Resting dots stay in the glass, faint and even. A voice brings them out of it, smaller the further they get.
        float power = rest * exp(-out / 4) + strength * (0.25 * voice + 0.85 * loud)
            * exp(-out / max(tune.z * mix(0.55, 1.1, loud) * mix(0.35, 1.0, lit_climb(m.y, size.y, taper)), 1.0));
        power *= smoothstep(4.0, 26.0, m.y) * lit_climb(m.y, size.y, taper);
        float half_ = 0.95 * sqrt(saturate(power * 1.4)), far = max(off.x, off.y);
        dots[c] = (1 - smoothstep(half_ - 0.2, half_ + 0.2, far)) * saturate(power * 2.2) * 0.92;
        dark = max(dark, (1 - smoothstep(half_ + 0.2, half_ + 0.6, far)) * saturate(power * 2.6));
    }

    // The room it's drawn in has edges. The light mustn't.
    float edges = smoothstep(0.0, 24.0, min(room.y - position.y, room.x * 0.5 - abs(p.x))) * lit;
    float climb = lit_climb(p.y, size.y, taper), heat = 1.17 * here.x * climb;
    float3 rgb = lit_light(heat * 1.5, 0.45, mood) * (1 - exp(-1.9 * heat)) * 0.8;
    rgb = max(rgb, dots * lit_light(1, 0.45, mood)) * edges;
    float glow = max(rgb.r, max(rgb.g, rgb.b));
    float shade = (0.06 + 0.22 * voice) * exp(-max(d, 0.0) / 17) * smoothstep(0.0, 14.0, p.y) * climb * (1 - inside);
    float cover = (1 - (1 - shade) * (1 - tune.w * dark) * (1 - max(dim * (1 - smoothstep(-5.0, 3.0, d)), veil * climb * exp(-pow(max(d, 0.0) / 8, 2))))) * edges;
    float grain = lit_dither(position) * smoothstep(0.0, 0.02, heat) * edges;
    return half4(half3(saturate(rgb + grain)), half(saturate(glow + cover * (1 - glow) + grain)));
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
