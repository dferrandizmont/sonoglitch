#version 460 core

#include <flutter/runtime_effect.glsl>
#include "signature_common.glsl"

// Kaleido: the photo folded into a mirror mandala around the frame centre.
// Uniform ABI (28 floats, sampler 0): size 0..1, noise 2, light 3, motion 4,
// time 5, direction 6..7, cover scale 8..9, cover offset 10..11, bass 12,
// mid 13, treble 14, seed 15, fingerprint 16..19, mood 20..23, sign 24..27.
//
// Controls (unchanged meaning across styles):
//   noise  = how far the mirror has grown in from the frame edge: full-colour
//            reflections of the photo in every second wedge, the centre disc
//            and the other wedges staying the photo. Without noise there is no
//            mirror at all.
//   light  = tone and contrast: cold, deep and contrasty when dark; warm,
//            soft and open when bright. The thin seams are tinted likewise.
//   motion = trails along the motion direction, plus a slow spin of the mirror.
// Other signals only shape the pattern, scale and texture of the mirror (they
// never create it): bass = radial reflection ring, mid = wedge count 14 -> 16
// -> 18, treble = fine glass shimmer and colour dispersion on the seams,
// seed = spin tilt and zoom, mood.xy = <=4% colour gain, mood.z = chroma
// allowance of the added layer, mood.w = spectral tilt (moves up to 15% of the
// mirror mix into seam detail), sign.xy = <=12 degrees heading rotation of the
// mirror, sign.z = +-4% pulse.
// Budget: the fold and its reach are in short-side units (circular on any
// aspect); a mirrored sample that falls outside the frame is reflected back
// inside. The whole effect is one convex mix with the photo: at least 45% of
// the original always survives (SIGNATURE_MIN_ORIGINAL), at most half of the
// frame is ever mirrored, local brightness never rises past 118% of the
// trailed photo, and the capture micro-fingerprint comes last. The neutral
// photo is returned untouched.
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
// The mirror weight inside the effect.
const float MIRROR_STRENGTH = 1.0;

vec3 imageAt(vec2 p) {
    return texture(uImage, clamp(p * uUvScale + uUvOffset, 0.0, 1.0)).rgb;
}
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// The colour of a mirrored sample turns about the grey axis (a 34 degree hue
// turn), so every mirrored wedge reads against the photo, even in the dark.
vec3 turnHue(vec3 c) {
    return vec3(0.8833 * c.r - 0.2679 * c.g + 0.3845 * c.b,
        0.3845 * c.r + 0.8833 * c.g - 0.2679 * c.b,
        -0.2679 * c.r + 0.3845 * c.g + 0.8833 * c.b);
}

// A mirrored sample never outshines the photo it lands on: reflections add
// colour and shade, not highlights.
vec3 mirrorAt(vec2 p, float cleanLuma) {
    vec3 c = clamp(turnHue(imageAt(p)), 0.0, 1.0);
    return c * min(1.0, cleanLuma / max(luma(c), 0.000001));
}

// Rotation by a unit (cos, sin) pair, such as the heading axis in uSign.xy.
vec2 rotateBy(vec2 v, vec2 cs) {
    return vec2(cs.x * v.x - cs.y * v.y, cs.y * v.x + cs.x * v.y);
}

// Reflect a position back inside the frame instead of clamping it to the edge.
vec2 reflectInside(vec2 p) {
    return abs(mod(p + 1.0, 2.0) - 1.0);
}

// Fold one wedge count. Returns the screen UV of the mirrored source, the
// distance to the nearest mirror line (short-side units) via `border`, and the
// wedge parity (+-1) via `facet`.
vec2 foldedUv(float radius, float angle, float count, float spin, float ring,
    float zoom, float shimmer, vec2 scale, vec2 axisBack, out float border,
    out float facet) {
    float sector = TAU / count;
    // The mirrored wedge is read from the lower middle of the frame, where
    // photos keep their subject and detail; the seed only tilts that wedge.
    spin = spin + 1.5708 - sector * 0.25;
    float shifted = angle - spin;
    float cellIndex = floor(shifted / sector);
    float local = shifted - cellIndex * sector;
    float folded = abs(local - sector * 0.5);
    // folded is in [0, sector / 2]: sector / 2 on a mirror line, 0 mid-wedge.
    border = (sector * 0.5 - folded) * radius;
    facet = mod(cellIndex, 2.0) * 2.0 - 1.0;
    float sourceRadius = mix(radius, abs(radius - 0.32), ring) * zoom;
    float a = folded + spin;
    vec2 direction = vec2(cos(a), sin(a));
    // Fine glass shimmer along the wedge, at most 1.2% of the short side.
    vec2 target = direction * sourceRadius
        + vec2(-direction.y, direction.x) * shimmer * sin(sourceRadius * 140.0);
    return reflectInside(0.5 + rotateBy(target, axisBack) / scale);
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

    // Aspect-correct fold: units of the short side, origin at the centre.
    vec2 scale = uSize / max(min(uSize.x, uSize.y), 1.0);
    float phase = seed * 5.731;
    vec2 p = (uv - 0.5) * scale;
    vec2 axis = uSign.xy;
    vec2 axisBack = vec2(axis.x, -axis.y);
    vec2 pr = rotateBy(p, axis);
    float radius = length(pr);
    float angle = atan(pr.y, pr.x + 0.0000001);
    float tilt = clamp(uMood.w, -1.0, 1.0);
    vec2 direction = vec2(uMotionDir.x, -uMotionDir.y) / scale;

    float cleanLuma = luma(clean);
    vec3 color = clean;
    // The mirror is born from noise alone; the bands only reshape it. An idle
    // frame costs one tap, not the folds.
    if (n > 0.0) {
        // Slow spin with motion; a twist that grows with radius under noise.
        float pulse = 1.0 + 0.04 * clamp(uSign.z, -1.0, 1.0) * n;
        float spin = (seed - 0.5) * 1.1 + 0.12 * m * sin(uTime * 0.2)
            + 0.06 * n * sin(radius * 7.0 - uTime * 0.23 + phase);
        float ring = 0.55 * smoothstep(0.1, 0.9, b);
        float zoom = 0.8 + 0.06 * sin(phase * 0.7);
        float shimmer = 0.012 * t;

        // Wedge count crossfades 14 -> 16 -> 18 with mid. Two folds at most;
        // each fold decides on its own which wedges it mirrors.
        float x = md * 2.0;
        float weightA = max(0.0, 1.0 - x);
        float weightB = 1.0 - abs(x - 1.0);
        float weightC = max(0.0, x - 1.0);
        // Mirrored wedges are tinted glass (cold when dark, amber when bright),
        // so the wedge pattern reads on any photo.
        vec3 glass = mix(vec3(0.74, 0.84, 0.96), vec3(0.96, 0.84, 0.72),
            0.5 + 0.5 * light);
        vec3 gain = vec3(0.0);
        float lineDist = 0.0;
        float topWeight = 0.0;
        vec2 topUv = vec2(0.5);
        float border;
        float facet;
        if (weightA > 0.0) {
            vec2 sUv = foldedUv(radius, angle, 14.0, spin, ring, zoom, shimmer,
                scale, axisBack, border, facet);
            gain += weightA * step(0.0, facet) * (mirrorAt(sUv, cleanLuma) * glass - clean);
            lineDist += weightA * border;
            if (weightA > topWeight) {
                topWeight = weightA;
                topUv = sUv;
            }
        }
        if (weightB > 0.0) {
            vec2 sUv = foldedUv(radius, angle, 16.0, spin, ring, zoom, shimmer,
                scale, axisBack, border, facet);
            gain += weightB * step(0.0, facet) * (mirrorAt(sUv, cleanLuma) * glass - clean);
            lineDist += weightB * border;
            if (weightB > topWeight) {
                topWeight = weightB;
                topUv = sUv;
            }
        }
        if (weightC > 0.0) {
            vec2 sUv = foldedUv(radius, angle, 18.0, spin, ring, zoom, shimmer,
                scale, axisBack, border, facet);
            gain += weightC * step(0.0, facet) * (mirrorAt(sUv, cleanLuma) * glass - clean);
            lineDist += weightC * border;
            if (weightC > topWeight) {
                topWeight = weightC;
                topUv = sUv;
            }
        }

        // Where the mirror reaches: a circle (in short sides) that closes in
        // from beyond the frame corner to a protected centre disc as noise
        // grows, then a soft edge.
        float cornerRadius = length(scale * 0.5);
        float grown = clamp(n * pulse * (1.0 - 0.15 * tilt), 0.0, 1.0);
        float reach = mix(cornerRadius + 0.15, 0.30, pow(grown, 0.12));
        float zone = smoothstep(reach, reach + 0.14, radius);
        // Noise also raises how fully the wedges are mirrored; with the share
        // below, at most 55% of a pixel is ever mirror.
        color = clean + zone * MIRROR_STRENGTH * min(1.0, 1.1 * pow(grown, 0.75))
            * gain;

        // A thin light seam on every mirror axis (and on the bass ring).
        float seamWidth = 0.005 * (0.8 + 0.4 * (0.5 + 0.5 * light));
        float seam = 1.0 - smoothstep(0.0, seamWidth, lineDist);
        seam = max(seam, 0.6 * ring * (1.0 - smoothstep(0.0, 0.008,
            abs(radius - 0.32))));
        vec3 seamTint = mix(vec3(0.62, 0.80, 1.0), vec3(1.0, 0.74, 0.44),
            0.5 + 0.5 * light);
        float seamAmount = zone * seam * (0.40 + 0.12 * t)
            * (1.0 + 0.15 * tilt);
        color *= 1.0 + seamAmount * seamTint;
        // Treble disperses colour across the seams: red and blue slip apart.
        if (t > 0.0 && seamAmount > 0.0) {
            vec2 radial = pr / max(radius, 0.000001);
            vec2 tangent = rotateBy(vec2(-radial.y, radial.x), axisBack)
                / scale;
            vec2 shift = tangent * (0.010 * t);
            vec3 split = vec3(imageAt(topUv + shift).r, color.g,
                imageAt(topUv - shift).b);
            color = mix(color, split, 0.7 * t * zone * seam);
        }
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

    // Light: tone and contrast (scaled up a little, as the share below scales it down),
    // with a soft radial exposure.
    vec3 grade = vec3(1.0 + 0.11 * light, 1.0 - 0.02 * light,
        1.0 - 0.13 * light);
    color *= grade;
    color = 0.5 + (color - 0.5) * (1.0 - 0.18 * light);
    color *= 1.0 + 0.10 * light * cos(radius * 8.0);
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
    // Never brighter than 118% of the trailed photo: the mirror cannot add
    // highlights, while a trail may drag existing ones along the shake.
    float reference = max(luma(clean),
        luma(mix(clean, trailColor, EFFECT_SHARE * trailAmount)));
    float lift = luma(limited);
    float room = 1.18 * reference - luma(clean);
    limited *= lift > room ? clamp(room / lift, 0.0, 1.0) : 1.0;
    color = signatureMicroFingerprint(clean + limited, uv, uFingerprint);
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
