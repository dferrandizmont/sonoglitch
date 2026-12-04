#version 460 core

#include <flutter/runtime_effect.glsl>
#include "signature_common.glsl"

// Bleed: wet ink and colour running outwards from edges on absorbent paper.
// Fixed float indices: size 0..1, noise 2, light 3, motion 4, time 5,
// direction 6..7, cover scale 8..9, cover offset 10..11. Image is sampler 0.
//
// Controls (same meaning as every style):
//  noise  = how far and how wet the ink runs: dark or saturated colour fills
//           the paler paper beyond its edge up to a soft wet front, pools in
//           a darker rim there and settles into the paper grain. Zero is the
//           photo.
//  light  = tone and contrast only: cold, flat and dim at 0, warm and crisp
//           at 1.
//  motion = trails: the photo is dragged along the movement and the wet ink
//           runs further along it.
// Signals (bounded signature modulations, all inert at zero noise):
//  bass = broad tide (reach of the bleed), mid = eddies and wicking in the
//  wetness map, treble = pigment granulation, seed = wetness map and paper
//  phase, mood.x/.y = ink temperature and hue (<= 4% gain), mood.z = chroma
//  allowance for the spilled pigment, mood.w = reach/granulation tilt (15%
//  transfer), sign.xy = paper fibre axis (<= 12 degrees), sign.z = bleed
//  pulse (+/-4%).
// Budget: 1 tap (the photo), +12 bleed taps only while noise > 0, +3 trail taps
// only while moving: 1, 4, 13 or 16. Every sample offset is <= 5% of the short
// side (reach, wobble and movement stretch included), every channel keeps at
// least 45% of the photo (and moves at most 55% towards white), and local luma
// never exceeds 1.18 of the untouched photo (of the dragged photo while moving).
uniform vec2 uSize;
uniform float uNoise;
uniform float uLight;
uniform float uMotion;
uniform float uTime;
uniform vec2 uMotionDir;
uniform vec2 uUvScale;
uniform vec2 uUvOffset;
// Extended contract: bass 12, mid 13, treble 14, seed 15.
uniform float uBass;
uniform float uMid;
uniform float uTreble;
uniform float uSeed;
// Capture micro-fingerprint 16..19; zero disables it.
uniform vec4 uFingerprint;
// Contextual mood 20..23: warmth, hue, chroma allowance, spectral tilt.
uniform vec4 uMood;
// Contextual signature 24..27: orientation axis, rhythmic pulse, reserved.
uniform vec4 uSign;
uniform sampler2D uImage;

out vec4 fragColor;

const float TAU = 6.28318531;

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

vec3 imageAt(vec2 p) {
    return texture(uImage, clamp(p * uUvScale + uUvOffset, 0.0, 1.0)).rgb;
}

// How much pigment a sample carries: dark and saturated colour does, pale
// paper does not.
float inkAmount(vec3 c) {
    float chroma = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    return clamp(1.0 - luma(c) + 1.5 * chroma, 0.0, 1.5);
}

// Smooth value noise: grain without per-pixel stipple.
float vnoise(vec2 p, float seed) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = signatureHash(i, seed);
    float b = signatureHash(i + vec2(1.0, 0.0), seed);
    float c = signatureHash(i + vec2(0.0, 1.0), seed);
    float d = signatureHash(i + vec2(1.0, 1.0), seed);
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Tone and contrast, the only things light does. Dim light flattens and cools
// (highlights sink); bright light warms and adds an S-curve.
vec3 grade(vec3 c, float mood) {
    c = clamp(c, 0.0, 1.0);
    float dim = max(-mood, 0.0);
    float bright = max(mood, 0.0);
    c *= 1.0 - 0.17 * dim * smoothstep(0.25, 1.0, luma(c));
    vec3 s = c * c * (3.0 - 2.0 * c);
    c = mix(c, s, 0.34 * bright);
    return c * vec3(1.0 + 0.07 * mood, 1.0 + 0.005 * mood, 1.0 - 0.09 * mood);
}

// Both budgets together: every channel inside the retention envelope (at least
// 45% of the photo survives), then pulled towards that envelope's lower bound
// until luma meets the ceiling. The lower bound itself is always under it.
vec3 holdBudget(vec3 color, vec3 original, float ceilingLuma) {
    vec3 lo = original * 0.45;
    color = clamp(color, lo, lo + 0.55);
    if (luma(color) > ceilingLuma) {
        float room = luma(color) - luma(lo);
        color = lo + (color - lo) * clamp((ceilingLuma - luma(lo)) / max(room, 0.00001), 0.0, 1.0);
    }
    return color;
}

void main() {
    vec2 uv = FlutterFragCoord().xy / uSize;
    vec2 aspect = uSize / max(min(uSize.x, uSize.y), 1.0);
    vec2 q = (uv - 0.5) * aspect;
    float n = clamp(uNoise, 0.0, 1.0);
    // Noise and movement share one distortion budget: the trail eases off by
    // up to 55% as the noise rises.
    float m = clamp(uMotion, 0.0, 1.0) * (1.0 - 0.55 * clamp(uNoise, 0.0, 1.0));
    float light = clamp(uLight, 0.0, 1.0);
    float mood = 2.0 * light - 1.0;
    float bass = clamp(uBass, 0.0, 1.0);
    float mid = clamp(uMid, 0.0, 1.0);
    float treble = clamp(uTreble, 0.0, 1.0);

    vec3 original = imageAt(uv);
    vec2 dir = vec2(uMotionDir.x, -uMotionDir.y);
    vec2 trail = dir * 0.030 * m;
    vec3 base = original;
    if (m > 0.0) {
        // Three taps, none heavier than 18%: a hard edge is smeared, not ghosted.
        base = original * (1.0 - 0.52 * m);
        base += imageAt(uv - signatureLimitOffset(trail * 0.50 / aspect, uSize)) * 0.16 * m;
        base += imageAt(uv - signatureLimitOffset(trail * 0.80 / aspect, uSize)) * 0.18 * m;
        base += imageAt(uv - signatureLimitOffset(trail / aspect, uSize)) * 0.18 * m;
    }
    vec3 color = base;

    if (n > 0.0) {
        float amount = pow(n, 0.6) * (1.0 + 0.04 * uSign.z) * (1.0 - 0.6 * m);
        vec3 ph = vec3(0.0);
        if (uSeed > 0.0) {
            ph = vec3(signatureHash(vec2(1.0, 7.0), uSeed),
                signatureHash(vec2(11.0, 3.0), uSeed),
                signatureHash(vec2(5.0, 19.0), uSeed));
        }
        float tilt = uMood.w;
        vec2 rq = vec2(uSign.x * q.x - uSign.y * q.y, uSign.y * q.x + uSign.x * q.y);

        // Wetness map: uneven soaking of the paper. Mid brings finer eddies.
        float scale = 1.0 + 1.6 * mid;
        float soak = sin(dot(rq, vec2(5.1, 3.7)) * scale + ph.x * TAU + uTime * 0.11)
            * sin(dot(rq, vec2(-3.3, 6.2)) * scale + ph.y * TAU - uTime * 0.09);
        soak += 0.5 * sin(dot(rq, vec2(13.0, -9.0)) * scale + ph.z * TAU);
        float wet = mix(0.55, 1.0, smoothstep(-0.9, 0.9, soak));
        // Slow organic wobble that turns the taps into a wavering front.
        float wob = sin(dot(rq, vec2(33.0, 21.0)) + ph.x * TAU + uTime * 0.15)
            + sin(dot(rq, vec2(-25.0, 41.0)) + ph.y * TAU - uTime * 0.12);

        // Reach in short-side units. The whole range (noise, bass, wetness) is
        // scaled into the 5% budget instead of being clipped by it: the
        // farthest tap is reach * 1.12 (wobble) * (1 + 0.6 m) (movement
        // stretch). Tilt moves 15% between reach (bassy, -1) and granulation
        // (hissy, +1); only the bassy extreme meets the bound.
        float budget = 0.05 / (1.12 * (1.0 + 0.6 * m));
        float reach = budget * (0.70 + 0.16 * pow(n, 0.9) + 0.14 * bass)
            * (1.0 - 0.15 * tilt) * (0.6 + 0.4 * wet);
        reach = min(reach, budget);

        // Twelve taps on a spiral, turned by the wobble and stretched along the
        // movement: the wet ink runs with the camera. The ink the neighbourhood
        // carries is compared with the ink the pixel already has.
        float ownInk = inkAmount(base);
        float inkMean = 0.0;
        float nearSum = 0.0;
        vec3 meanColor = vec3(0.0);
        vec3 inkSum = vec3(0.0);
        float inkWeight = 0.0;
        // The golden angle is applied as an incremental rotation: one cos/sin
        // before the loop, none inside it.
        float firstAngle = 0.9 * wob + ph.z * TAU;
        vec2 turn = vec2(cos(firstAngle), sin(firstAngle));
        const vec2 golden = vec2(-0.7390089, 0.6736956);
        // The twelve radii grow evenly from 0.204 to 0.979 of the reach: no sqrt
        // and no table inside the loop.
        float spiral = 0.2041;
        for (int i = 0; i < 12; i++) {
            float radius = reach * spiral * (1.0 + 0.06 * wob);
            vec2 o = turn * radius;
            o += dir * (dot(o, dir) * 0.6 * m);
            turn = vec2(turn.x * golden.x - turn.y * golden.y,
                turn.x * golden.y + turn.y * golden.x);
            vec3 c = imageAt(uv + o / aspect);
            float ink = inkAmount(c);
            // Nearer taps count more, so the front has no ring steps.
            float near = 1.25 - spiral;
            spiral += 0.07044;
            inkMean += ink * near;
            nearSum += near;
            meanColor += c * near;
            float w = ink * ink * ink * ink + 0.01;
            inkSum += c * w;
            inkWeight += w;
        }
        inkMean /= nearSum;
        meanColor /= nearSum;
        vec3 inkColor = inkSum / inkWeight;

        // The wet front: only a paler pixel with ink around it is filled, with
        // a soft but defined edge.
        float press = 1.8 * max(inkMean - ownInk, 0.0);
        float front = smoothstep(0.02, 0.34, press);
        // Thin ink spreads out: a line or spark denser than its surroundings
        // loses pigment to them (diffusion flattens the peaks).
        float thin = smoothstep(0.01, 0.25, 3.0 * max(ownInk - inkMean, 0.0));
        // Dye runs further than neutral grey ink: colourful ink soaks in more.
        float dye = max(
            max(inkColor.r, max(inkColor.g, inkColor.b))
                - min(inkColor.r, min(inkColor.g, inkColor.b)),
            max(base.r, max(base.g, base.b)) - min(base.r, min(base.g, base.b)));
        float soaking = 0.35 + 0.65 * clamp(4.0 * dye, 0.0, 1.0);

        // Pigment: saturated as wet ink is, within the chroma allowance;
        // warmth and hue are at most a 4% gain on the ink.
        float spillSat = 1.0 + 0.40 * amount * uMood.z;
        vec3 grey = vec3(luma(inkColor));
        inkColor = clamp(grey + (inkColor - grey) * spillSat, 0.0, 1.0);
        vec3 shift = clamp(uMood.x * vec3(1.0, 0.0, -1.0)
            + uMood.y * vec3(0.5, -0.5, 1.0), -1.0, 1.0);
        inkColor = min(inkColor * (1.0 + 0.04 * shift), vec3(1.0));

        float fill = clamp(amount * wet * 1.0 * soaking * front, 0.0, 1.0);
        color = mix(base, inkColor, fill);
        color = mix(color, meanColor, clamp(amount * wet * 1.0 * soaking * thin, 0.0, 1.0));

        // Pigment pools in a darker rim where the front stops.
        float rim = 4.0 * front * (1.0 - front);
        color *= 1.0 - 0.38 * rim * amount * (0.5 + 0.5 * wet) * soaking;

        // Granulation: pigment settles in the grain of the paper, only where
        // there is ink. Hissier with treble and tilt.
        float grain = max(0.0026, 2.0 / min(uSize.x, uSize.y));
        float tooth = vnoise(rq / grain + ph.xy * 89.0, 0.43);
        float fibre = vnoise(vec2(rq.x / (grain * 6.0), rq.y / (grain * 1.5))
            + ph.yz * 53.0, 0.71);
        float presence = clamp(fill * 1.6 + rim * amount * 0.5, 0.0, 1.0);
        float granulation = (0.12 + 0.24 * treble) * (1.0 + 0.15 * tilt);
        color *= 1.0 - granulation * presence * (0.35 * tooth + 0.65 * fibre);
    }

    color = grade(color, mood);
    // Never more than 18% brighter than the untouched photo, locally; light
    // carried by the trail itself (the dragged photo) is allowed.
    float ceilingLuma = 1.18 * max(luma(original), luma(base));
    color = holdBudget(color, original, ceilingLuma);
    color = signatureMicroFingerprint(clamp(color, 0.0, 1.0), uv, uFingerprint);
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
