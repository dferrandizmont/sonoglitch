#version 460 core

#include <flutter/runtime_effect.glsl>
#include "signature_common.glsl"

// Mosaic: the photo rebuilt from irregular glass tiles with grout lines.
// Uniform ABI (28 floats, sampler 0): size 0..1, noise 2, light 3, motion 4,
// time 5, direction 6..7, cover scale 8..9, cover offset 10..11, bass 12,
// mid 13, treble 14, seed 15, fingerprint 16..19, mood 20..23, sign 24..27.
//
// Controls (unchanged meaning across styles):
//   noise  = how much of the tiled layer replaces the photo, and how far the
//            tiles drift out of their lattice. Without noise there are no tiles.
//   light  = tone and contrast: deep cold tiles with dark grout when dark;
//            warm, soft glaze with pale grout when bright.
//   motion = trails along the motion direction; the tile colours also slide
//            that way.
// Other signals only shape the pattern, scale and texture of the tile layer
// (they never create it): bass = tile scale (up to 15% larger tiles), mid =
// how irregular the tiles are, treble = glaze sparkle, seed = lattice offset
// and jitter phase, mood.xy = <=4% colour gain, mood.z = chroma allowance of
// the added layer, mood.w = spectral tilt (moves up to 15% of the tile mix into
// bevel detail), sign.xy = <=12 degrees heading rotation of the lattice,
// sign.z = +-4% pulse.
// Budget: geometry is in short-side units (square tiles on any aspect). The
// whole effect is one convex mix with the photo: at least 45% of the original
// always survives (SIGNATURE_MIN_ORIGINAL), local brightness never rises past
// 118% of the trailed photo, and the capture micro-fingerprint comes last. The
// neutral photo is returned untouched.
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

const float TAU = 6.2831853;
// The photo always keeps at least this share of itself.
const float EFFECT_SHARE = 1.0 - SIGNATURE_MIN_ORIGINAL;
// Tiles along the short side at rest.
const float TILES = 20.0;

vec3 imageAt(vec2 p) {
    return texture(uImage, clamp(p * uUvScale + uUvOffset, 0.0, 1.0)).rgb;
}
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// Rotation by a unit (cos, sin) pair, such as the heading axis in uSign.xy.
vec2 rotateBy(vec2 v, vec2 cs) {
    return vec2(cs.x * v.x - cs.y * v.y, cs.y * v.x + cs.x * v.y);
}

// A tap at `target`, at most 5% of the short side from the output pixel `uv`.
vec3 boundedAt(vec2 uv, vec2 target) {
    return imageAt(uv + signatureLimitOffset(target - uv, uSize));
}

// Cheap arithmetic hash of a lattice cell; the cell alone decides it, so the
// seed and time only move tiles continuously.
vec2 cellHash(vec2 cell) {
    vec3 p = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.xx + p.yz) * p.zy);
}

// Where the tile of a lattice cell sits: its cell centre plus a bounded wander
// (at most 0.30 of a cell on each axis, so the 3 x 3 search never clips).
vec2 tilePoint(vec2 cell, float reach, float drift, vec2 phaseCs) {
    vec2 h = cellHash(cell);
    vec2 wander = rotateBy((cellHash(cell + 3.7) - 0.5) * 2.0, phaseCs);
    return cell + 0.5 + reach * ((h - 0.5) * 1.6 + 0.2 * drift * wander);
}

void main() {
    vec2 uv = FlutterFragCoord().xy / uSize;
    vec3 clean = imageAt(uv);
    float n = clamp(uNoise, 0.0, 1.0);
    float b = clamp(uBass, 0.0, 1.0);
    float md = clamp(uMid, 0.0, 1.0);
    float t = clamp(uTreble, 0.0, 1.0);
    float m = clamp(uMotion, 0.0, 1.0);
    float light = clamp(uLight, 0.0, 1.0) * 2.0 - 1.0;
    float seed = clamp(uSeed, 0.0, 1.0);

    // Aspect-correct frame: units of the short side, origin at the centre.
    vec2 scale = uSize / max(min(uSize.x, uSize.y), 1.0);
    vec2 p = (uv - 0.5) * scale;
    vec2 axis = uSign.xy;
    vec2 axisBack = vec2(axis.x, -axis.y);
    vec2 latticeShift = vec2(seed * 7.3, seed * 3.1);
    float tiles = TILES * (1.0 - 0.15 * b);
    vec2 grid = rotateBy(p, axis) * tiles + latticeShift;
    vec2 direction = vec2(uMotionDir.x, -uMotionDir.y) / scale;
    float tilt = clamp(uMood.w, -1.0, 1.0);

    vec3 color = clean;
    // The tile layer is born from noise alone; the bands only reshape it. An
    // idle frame costs one tap, not the tile search.
    if (n > 0.0) {
        float phase = seed * 5.731 + uTime * 0.31;
        vec2 phaseCs = vec2(cos(phase), sin(phase));
        // Nearest and second nearest tile points (3 x 3 cells around the pixel).
        float reach = 0.18 + 0.09 * md;
        float drift = min(1.0, 4.0 * n);
        vec2 base = floor(grid);
        float d1 = 81.0;
        float d2 = 81.0;
        vec2 near1 = vec2(0.0);
        vec2 near2 = vec2(0.0);
        vec2 cell1 = vec2(0.0);
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec2 cell = base + vec2(float(i), float(j));
                vec2 point = tilePoint(cell, reach, drift, phaseCs);
                vec2 gap = grid - point;
                float d = dot(gap, gap);
                if (d < d1) {
                    d2 = d1;
                    near2 = near1;
                    d1 = d;
                    near1 = point;
                    cell1 = cell;
                } else if (d < d2) {
                    d2 = d;
                    near2 = point;
                }
            }
        }
        float edge = 0.5 * (sqrt(d2) - sqrt(d1));

        // Tile colour: three taps around the tile centre, in the unrotated
        // frame, pushed along the motion direction so tiles slide with shake.
        vec2 tileUv = 0.5 + rotateBy((near1 - latticeShift) / tiles, axisBack)
            / scale;
        tileUv -= direction * 0.03 * m;
        vec2 h = cellHash(cell1 + 17.0);
        vec2 spread = (h - 0.5) * (0.5 / tiles) / scale;
        // Tile-centre displacement, motion slide and spread together stay
        // within 5% of the short side from this pixel (the signed-path bound).
        vec3 tile = 0.5 * boundedAt(uv, tileUv)
            + 0.25 * boundedAt(uv, tileUv + spread)
            + 0.25 * boundedAt(uv, tileUv - spread);

        // Hand-laid tone variation, bevel on the lit rim, glaze sparkle, grout.
        float variation = (h.x - 0.5) * 2.0;
        tile *= 1.0 + (0.10 * (0.4 + 0.6 * n) + 0.10 * t) * variation;
        vec2 toEdge = normalize(near2 - near1 + vec2(0.000001));
        vec2 lightDir = normalize(vec2(-0.6, -0.8));
        float rim = 1.0 - smoothstep(0.03, 0.17, edge);
        float bevel = rim * dot(toEdge, -lightDir);
        tile *= 1.0 + (0.16 + 0.06 * t) * (1.0 + 0.15 * tilt) * bevel;
        vec2 local = grid - near1;
        vec2 spot = (cellHash(cell1 + 41.0) - 0.5) * 0.5;
        float glint = pow(max(0.0, 1.0 - distance(local, spot) * 2.6), 4.0);
        tile += t * 0.30 * glint * mix(vec3(0.85, 0.92, 1.0),
            vec3(1.0, 0.90, 0.72), 0.5 + 0.5 * light);
        float grout = 1.0 - smoothstep(0.025, 0.085, edge);
        // Grout: deep and cold in the dark, a faint shadow at rest, pale in
        // the light.
        float groutGain = mix(-0.45, 0.10, 0.5 + 0.5 * light) - 0.16;
        tile *= 1.0 + grout * groutGain;
        // Glass tiles are a little richer in colour than the photo they copy.
        tile = vec3(luma(tile)) + (tile - vec3(luma(tile))) * 1.12;

        // How much of the tiled layer replaces the photo (before the share).
        float pulse = 1.0 + 0.04 * clamp(uSign.z, -1.0, 1.0) * n;
        // Under a strong shake the trails take over from the tiles.
        float amount = min(1.0, pow(n, 0.5) * pulse)
            * (1.0 - 0.15 * tilt) * (1.0 - m * m);
        float cleanLuma = luma(clean);
        float tileLuma = luma(tile);
        // Colour follows the tile fully; shapes keep more of the photo's edges.
        color = vec3(mix(cleanLuma, tileLuma, 0.65 * amount))
            + mix(clean - cleanLuma, tile - tileLuma, min(1.0, amount));
    }

    // Motion trails along the shake direction: a convex blend of the photo
    // shifted behind the shake, never more than 68% of the effect.
    vec3 trailColor = clean;
    float trailAmount = 0.68 * m;
    if (m > 0.0) {
        trailColor = (imageAt(uv - direction * 0.015 * m) * 0.28
            + imageAt(uv - direction * 0.031 * m) * 0.24) / 0.52;
        color = mix(color, trailColor, trailAmount);
    }

    // Light: tone and contrast (scaled up a little, as the share below scales it down).
    vec3 grade = vec3(1.0 + 0.11 * light, 1.0 - 0.02 * light,
        1.0 - 0.13 * light);
    color *= grade;
    color = 0.5 + (color - 0.5) * (1.0 - 0.18 * light);
    color = clamp(color, 0.0, 1.0);

    // Mood: <=4% colour gain, and a chroma allowance on whatever was added.
    // Only the primary controls wake it: bands alone never recolour a frame.
    float activity = max(max(n, abs(light)), m);
    vec3 tone = clamp(uMood.x * vec3(1.0, 0.0, -1.0)
        + uMood.y * vec3(0.5, -0.5, 1.0), -1.0, 1.0);
    color *= 1.0 + 0.04 * activity * tone;
    vec3 added = color - clean;
    color = clean + vec3(luma(added)) + (added - vec3(luma(added))) * uMood.z;

    // The retention floor: one convex mix, so at least 45% of the photo stays.
    vec3 limited = (clamp(color, 0.0, 1.0) - clean) * EFFECT_SHARE;
    // Never brighter than 118% of the trailed photo: tiles cannot add
    // highlights, while a trail may drag existing ones along the shake.
    float reference = max(luma(clean),
        luma(mix(clean, trailColor, EFFECT_SHARE * trailAmount)));
    float lift = luma(limited);
    float room = 1.18 * reference - luma(clean);
    limited *= lift > room ? clamp(room / lift, 0.0, 1.0) : 1.0;
    color = signatureMicroFingerprint(clean + limited, uv, uFingerprint);
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
