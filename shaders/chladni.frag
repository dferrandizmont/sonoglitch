#version 460 core

#include <flutter/runtime_effect.glsl>
#include "signature_common.glsl"

// Chladni: sand gathering on the nodal lines of a vibrating plate.
// Fixed float indices: size 0..1, noise 2, light 3, motion 4, time 5,
// direction 6..7, cover scale 8..9, cover offset 10..11. Image is sampler 0.
//
// Controls (same meaning as every style):
//  noise  = how much sand is deposited: line width, density, relief and the
//           pull of the photo towards the nodal lines. Zero is the photo.
//  light  = tone and contrast only: cold, flat and dim at 0, warm and crisp
//           at 1 (the sand tone follows it).
//  motion = trails: the photo is dragged along the movement; the plate sloshes.
// Signals (bounded signature modulations, all inert at zero noise):
//  bass = low plate modes (large cells), mid = mode spacing (finer lattice),
//  treble = dust scattered around the lines, seed = plate phase and offset,
//  mood.x/.y = sand temperature and hue (<= 4% gain), mood.z = chroma
//  allowance, mood.w = bass/dust tilt (15% transfer), sign.xy = plate axis
//  (<= 12 degrees), sign.z = deposit pulse (+/-4%).
// Budget: 1 tap (the photo), +1 with sand, +3 trail taps while moving: 1, 2, 4
// (moving, no sand) or 5 (sand and moving). Every sample offset is <= 5% of the
// short side, every channel keeps at least 45% of the photo (and moves at most
// 55% towards white), and local luma never exceeds 1.18 of the untouched photo
// (of the dragged photo while moving), solved together.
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

const float PI = 3.14159265;
const float TAU = 6.28318531;

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

vec3 imageAt(vec2 p) {
    return texture(uImage, clamp(p * uUvScale + uUvOffset, 0.0, 1.0)).rgb;
}

// Integer plate mode with a short, continuous glide to the next one.
float mode(float x) {
    return floor(x) + smoothstep(0.30, 0.70, fract(x));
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

// The three trailing taps of the drag (none heavier than 18%, so a hard edge is
// smeared instead of ghosted), already weighted by the movement.
vec3 trailTaps(vec2 uv, vec2 trail, float m, vec2 aspect) {
    return (imageAt(uv - signatureLimitOffset(trail * 0.50 / aspect, uSize)) * 0.16
        + imageAt(uv - signatureLimitOffset(trail * 0.80 / aspect, uSize)) * 0.18
        + imageAt(uv - signatureLimitOffset(trail / aspect, uSize)) * 0.18) * m;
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
    // The photo dragged along the movement, without the nodal gather: the
    // reference for the brightness ceiling.
    vec3 dragged = original;
    vec3 trailSum = vec3(0.0);
    if (m > 0.0) {
        trailSum = trailTaps(uv, trail, m, aspect);
        dragged = original * (1.0 - 0.52 * m) + trailSum;
    }
    vec3 color = dragged;

    if (n > 0.0) {
        float amount = pow(n, 0.8) * (1.0 + 0.04 * uSign.z);
        vec3 ph = vec3(0.0);
        if (uSeed > 0.0) {
            ph = vec3(signatureHash(vec2(1.0, 7.0), uSeed),
                signatureHash(vec2(11.0, 3.0), uSeed),
                signatureHash(vec2(5.0, 19.0), uSeed));
        }
        float tilt = uMood.w;

        // Plate coordinates: one plate per short side, rotated by the axis,
        // offset by the seed and sloshed along the movement.
        vec2 rq = vec2(uSign.x * q.x - uSign.y * q.y, uSign.y * q.x + uSign.x * q.y);
        vec2 slosh = dir * (0.022 * m * sin(uTime * 0.9))
            + 0.003 * vec2(sin(uTime * 0.6), cos(uTime * 0.5));
        vec2 plate = rq + 0.5 + (ph.xy - 0.5) * 0.10 * (uSeed > 0.0 ? 1.0 : 0.0) + slosh;
        // A slightly imperfect plate: sand lines wander a little.
        plate += 0.0035 * vec2(sin(rq.y * 9.0 + ph.z * TAU),
            cos(rq.x * 8.0 - ph.x * TAU));

        // Whole modes most of the time (square-plate symmetry), eased between them.
        float a = mode(4.0 + 4.0 * bass + 0.9 * ph.z);
        float b = a + 1.0 + mode(1.0 + 5.0 * mid);
        float ax = a * PI * plate.x;
        float ay = a * PI * plate.y;
        float bx = b * PI * plate.x;
        float by = b * PI * plate.y;
        float sax = sin(ax), cax = cos(ax), say = sin(ay), cay = cos(ay);
        float sbx = sin(bx), cbx = cos(bx), sby = sin(by), cby = cos(by);
        float f = cax * cby - cbx * cay;
        vec2 grad = PI * vec2(-a * sax * cby + b * sbx * cay,
            -b * cax * sby + a * cbx * say);
        float gl = max(length(grad), 1.5);
        // Signed distance to the nearest node, in short-side units.
        float sd = f / gl;
        float d = abs(sd);
        // The node normal, rotated from plate space back to the image.
        vec2 gp = grad / gl;
        vec2 gu = vec2(uSign.x * gp.x + uSign.y * gp.y, -uSign.y * gp.x + uSign.x * gp.y);

        // Line width: bass and noise widen it; tilt moves 15% between the
        // wide lines and the dust (the sum stays fixed).
        float wander = 0.80 + 0.40 * sin(rq.x * 5.3 + rq.y * 3.1 + ph.x * TAU);
        float density = clamp(12.0 / (a + b), 0.55, 1.2);
        float w = (0.0036 + 0.0070 * n) * density * (1.0 + 0.22 * bass)
            * (1.0 - 0.15 * tilt) * wander;

        float t = d / w;
        float heap = exp(-t * t);

        // Gather: the photo is drawn towards the node (content from farther
        // away is shown nearer to the line). Zero on the node and far from it.
        float pullShape = (d / (w * 2.2)) * exp(1.0 - (d / (w * 2.2)));
        vec2 pull = sign(sd) * gu * (0.009 * amount * pullShape);
        float vib = 0.0012 * amount * heap * sin(uTime * 6.0 + f * 12.0);
        vec2 off = signatureLimitOffset((pull + gu * vib) / aspect, uSize);
        vec3 gathered = imageAt(uv + off);
        if (m > 0.0) gathered = gathered * (1.0 - 0.52 * m) + trailSum;

        // Sand: a solid core with grainy, probabilistic edges and dust.
        float grain = max(0.0030, 1.6 / min(uSize.x, uSize.y));
        vec2 cell = floor(rq / grain + ph.xy * 97.0);
        float g1 = signatureHash(cell, 0.31);
        float g2 = signatureHash(cell + vec2(41.0, 13.0), 0.77);
        float dust = (0.35 + 0.80 * treble) * (1.0 + 0.15 * tilt);
        float scatter = step(g1, exp(-t * t * 0.30) * dust * 0.80);
        float core = 1.0 - smoothstep(0.45, 1.05, t);
        float cover = max(core * (0.78 + 0.22 * g2), scatter * 0.80);

        // Relief: a heap lit from the upper left. Positive lit, negative shadow.
        vec2 lightDir = vec2(-0.6, -0.8);
        float relief = clamp(2.0 * (sd / w) * heap * dot(gu, lightDir), -1.0, 1.0);

        // Sand tone: pale mineral, temperature following light, nudged by
        // warmth and hue (<= 4% gain); the chroma allowance bounds saturation.
        vec3 tone = mix(vec3(0.70, 0.76, 0.86), vec3(1.0, 0.90, 0.70), light);
        vec3 shift = clamp(uMood.x * vec3(1.0, 0.0, -1.0)
            + uMood.y * vec3(0.5, -0.5, 1.0), -1.0, 1.0);
        tone *= 1.0 + 0.04 * shift;
        tone = mix(vec3(luma(tone)), tone, uMood.z);
        float lit = luma(gathered);
        vec3 sandy = tone * (0.28 + 0.90 * lit);
        sandy *= 0.94 + 0.06 * g1;
        sandy = mix(gathered, sandy, 0.80 * cover);
        sandy *= 1.0 + 0.22 * relief * (0.35 + 0.65 * cover);
        // A glint on a few grains.
        sandy *= 1.0 + 0.14 * step(0.97, g2) * cover;
        color = mix(gathered, sandy, clamp(amount, 0.0, 1.0));
    }

    color = grade(color, mood);
    // Never more than 18% brighter than the untouched photo, locally; light
    // carried by the trail itself (the dragged photo) is allowed, the nodal
    // gather is not, so the ceiling does not jump when motion crosses zero.
    float ceilingLuma = 1.18 * max(luma(original), luma(dragged));
    color = holdBudget(color, original, ceilingLuma);
    color = signatureMicroFingerprint(clamp(color, 0.0, 1.0), uv, uFingerprint);
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
