# Datamosh and Risograph: agreed specification (not implemented yet)

Status: specified 2026-12-03 for a release after 1.2.0. Both styles stay hidden (`isPlaceholder: true`) until
implemented and their look is approved by the owner.

How it was decided: two independent specs (Astra, Neon), then a two-round debate; both advisors agreed on every
point (`AGREE-READY`). The table below overrides anything in the base spec that follows it.

## Resolved points (override the base spec)

| Point | Decision | Reason |
|---|---|---|
| 1. Datamosh colour | Move all 3 RGB channels together in each displaced block. Set chroma blocking and seam ringing to zero. | A displaced fragment of a face or wheel remains recognizable at the seam, and carrying RGB together saves a chroma texture read. |
| 2. Datamosh damage | At noise `1`, select **18.75%** of blocks nominally, in adjacent groups of 3 that share a displacement vector. Retain at least **45%** of the original RGB at every pixel and cap final changes above **96 codes** at **20%** of image area. | Three adjacent blocks carry enough of an outline to read as a lost frame while leaving most of the subject intact. |
| 3. Light extremes | Use mild grades, interpolated linearly through identity at light `0.5`. At light `0` and `1`, respectively, Datamosh uses contrast slopes **0.82 / 1.18** about mid-grey and RGB gains `(0.90, 1, 1.10)` / `(1.10, 1, 0.90)`. Risograph uses **0.80 / 1.20** and `(0.90, 0.98, 1.08)` / `(1.08, 1.01, 0.90)`, with fixed relative ink weights. | Light stays legible on a quiet, stationary photo while preserving shadow detail and the cobalt–vermilion overprint. |
| 4. Risograph screen, registration and time | Use **40 cells per short side**. Let `S` be that side’s length. Offset the plates in opposite directions by `noise × S × (0.006 + 0.003 sin(0.9t))` each. At noise `1`, mean separation is **1.2% of S** and peak separation is **1.8%**. Freeze `t` at shutter. **No exemption.** | The coarser screen gives about 5 pixels per cell on a 202 px preview, and smooth drum wobble serves the test every visible style faces at noise `1` on its 32×24 fixture: mean absolute RGB8 change **>0.5** from `1.25` to `4.0` s and **<2** from `1.25` to `1.251` s. |
| 5. Smart Pick | Add **2** second-choice entries: `moving = [tape, datamosh, prism]` and `calmBright = [prism, risograph, phosphor, tape]`. | Smart Pick takes the first available ID, so a full registry keeps its current picks and a reduced registry gets a movement or print fallback. |

## Base specification


**Datamosh** should look like a video decoder has carried pieces of a moving subject into the wrong blocks. **Risograph** should look like two translucent spot inks printed slightly out of register on the same sheet. A designer should be able to show the difference using the same photograph and the same three readings.

Both styles are hidden by `isPlaceholder: true`, but both shaders already render substantial recipes. The registry comment describing a pass-through is inaccurate for these two entries. The numerical values below are proposed implementation targets. No files were modified, and no tests or device benchmarks were run. [Style registry](../../lib/effects/style_definition.dart) · [Effects contract](../../AGENTS.md) · [Product specification](../../docs/SPEC.es.md)

## Contract for both styles

- **Neutral is noise 0, light 0.5, motion 0.** At neutral, reproduce the cover-fitted source for every time, seed, sound spectrum and sensor reading. Apply the shared fingerprint last. A zero fingerprint gives exact identity at the same sampling size. A nonzero fingerprint may change each RGB channel by at most one 8-bit code. Alpha stays opaque.
- **Use one displacement and retention budget.** Let `S` be the shorter side of the rendered photo area. Express geometry in units of `S`, sum the offsets for each source tap, then limit its vector length to `0.05S`. Apply the cover transform and clamp sampling at the image edge. After movement, texture and light grading, mix **45% untouched source with 55% processed color**, then fingerprint. These limits apply with all controls and signatures active together. Tape and Thermal provide precedents for the shared helpers. [Signature helpers](../../shaders/signature_common.glsl) · [Tape](../../shaders/tape.frag) · [Thermal](../../shaders/thermal.frag)
- **Freeze once at the shutter.** Use the existing 1.5-second ambient snapshot, pending-shot seed, capture fingerprint, style and animation time taken before asynchronous camera capture. Use the existing photo rotation and mirror mapping for motion direction. Render the decoded, cropped photo at the chosen export quality. Preview, result thumbnails, style reselection and export use the same recipe. Repeating a render with the same source, framing, size and snapshot must produce identical bytes on the same backend. A live camera frame and a later sensor exposure can contain different subject detail. [Shutter path](../../lib/features/viewfinder/viewfinder_controller.dart) · [Effect renderer](../../lib/effects/effect_renderer.dart) · [Result style rendering](../../lib/features/result/result_style_stills.dart)
- **Keep the three controls independently legible.** Noise must work with silent bands, light on a quiet stationary scene, and motion at zero noise. Use the renderer’s fading direction vector, with sensor X right and Y up. A zero-length direction gives zero trail. The recipes use only the signature lanes named below. All other contextual lanes, including the reserved lane, have zero effect.

## Datamosh

**Identity and selector copy — “Pieces of the last movement catch in the frame.”** A sharp piece of an outline reappears inside a square block, carrying the original subject’s color and fine detail. For the selector image, use a moving cyclist crossing a vertical post. The displaced pieces of the wheel and post should remain identifiable.

| Control | 0 | 0.5 | 1 |
|---|---|---|---|
| Noise | Every block decodes cleanly. | Selected blocks mix 50% reconstructed detail into the processed image. A few edges appear stuck in the wrong place. | Selected blocks use the full reconstruction. Abrupt seams reveal fragments of the same subject. |
| Light | Cool, flatter compression grade. Contrast slope **0.82** about mid-grey, RGB gains **0.90 / 1 / 1.10**. | Source tone and contrast. | Warm, harder compression grade. Slope **1.18**, gains **1.10 / 1 / 0.90**. |
| Motion | One sharp exposure. Noise can still misplace a block. | One-sided echo reaches **1.5% of S** along the measured movement. | Echo reaches **3% of S**. The repeated edge ends abruptly at damaged block boundaries. |

**Block recipe.** Use square macroblocks of side `S/48`, with one hash-selected lane per horizontal group of eight. This gives 12.5% nominal damaged area over complete groups. Feather inward over 8% of a cell. Within a selected block, every pixel uses the same displacement, preserving the texture and orientation of the copied detail. Mix a full-offset tap and a half-offset tap **75:25**. The nominal full offset is `0.024S`. Use noise linearly as the reconstruction weight. Limit reconstructed luma to **1.18 times local source luma** before the noise mix to prevent white flashes on dark edges. Keep the photographic palette. Interpolate the light grade linearly between the table values and clamp the graded color before final retention.

**Smear direction and time.** Use a deterministic virtual previous prediction. Each block gets a seed-phased unit direction from its integer cell ID. Rotate that direction smoothly by `0.20 × sin(2πt/3 + blockPhase)` radians, where `t` is the shared clock in seconds. A block’s carried detail comes from sampling backward along this vector. Bias the vector toward the measured screen direction by `0.75 × motion × directionStrength`, using a linear vector blend without renormalizing it. Separately, mix the current image with half- and full-length backward movement taps, each weighted `0.4 × motion`; the current tap gets the remaining weight. Apply the same movement offsets to the damaged reconstruction and limit the **combined** offsets. This makes motion visible even when every block decodes cleanly.

This choice simulates a lost prediction from the current image. It uses no previous camera texture, codec motion vectors, optical flow or feedback buffer. A still reconstructs the same block field from frozen time, seed and direction against the full-resolution photo. Imports and the first frame after a camera switch work identically. The visual limitation is specific: a subject that has completely left the source frame cannot reappear in a damaged block.

**Bounded signature.** Bass scales the carried offset from **1.00–1.15×**. Mid changes the full-offset share from **75–85%**, taking the difference from the half-offset share. Treble tightens the inward feather from **8% to 3%** of a cell. Seed shifts the vector phase by up to one turn. These variations act only inside the noise-weighted reconstruction. They cannot select additional damaged blocks, create motion, or alter the grade.

**Current shader and gaps.** The four-tap prototype already has one-in-eight selection, a full/half ghost, smooth time variation, a local luma ceiling and same-image reconstruction. Its grid is 64 cells across **width**, and its vector and shear use width units. The `energy` expression makes bass, mid or treble damage the image at zero noise. Motion shears the whole source without retaining a stationary reference. The light formula scales brightness on both sides of midpoint without implementing the specified contrast slopes. The included signature helpers are unused, so the recipe lacks the combined short-side clamp, final original floor and capture fingerprint. [Current Datamosh shader](../../shaders/datamosh.frag)

## Risograph

**Identity and selector copy — “Two dry inks meet slightly out of register.”** Cobalt dots and vermilion dots sit on separate screens. Their overlap darkens, and gaps reveal the photograph as paper. For the selector image, use a red fruit with a dark leaf against a pale wall. Show the plate separation on the silhouette and the dots in the midtones.

| Control | 0 | 0.5 | 1 |
|---|---|---|---|
| Noise | Clean continuous-tone photo. No dots, registration error or grain. | Half-strength ink deposit. Each plate sits **0.12% of S** off register in opposite directions. | Full-strength deposit. Each plate sits **0.24% of S** off register, giving **0.48%** total plate separation. |
| Light | Cool, soft proof. Contrast slope **0.80** about mid-grey, RGB gains **0.90 / 0.98 / 1.08**. | Neutral paper response. The two ink colors retain their specified balance. | Warm, punchier proof. Slope **1.20**, paper gains **1.08 / 1.01 / 0.90**. |
| Motion | Sheet and both impressions are sharp. | A lighter second impression trails the subject **1% of S** along the measured direction. | Paper-feed echo reaches **2% of S**. Both plates travel together, preserving their relative registration. |

**Ink, paper and grain.** Use sRGB cobalt **`#2447A8`**, vermilion **`#E44B35`**, and warm unprinted stock **`#F5EBDD`** as the UI swatches. The photograph supplies the paper’s local brightness and texture. The light grade supplies its warmth, so there is no opaque paper fill. Interpolate grade values linearly and apply them once after the ink and feed stages.

- Set both screens to **60 cells per short side**, cobalt at **15°**, vermilion at **75°**. Use round dots. For each plate, evaluate both its screen and its coverage at the same registered coordinate. Apply opposite registration offsets along the sheet’s horizontal axis.
- For normalized source RGB and Rec.709 luma `Y`, set cobalt coverage to `clamp(1 − Y + 0.5(B − R), 0, 1)` and vermilion coverage to `clamp(1 − Y + 0.5(R − B), 0, 1)`. Radius is `0.17 × sqrt(coverage)` cells. White takes no ink, shadows can take both, and red and blue subjects favor their respective plate. The two full-radius discs occupy at most **18.2% nominal area** in aggregate. Antialias dot edges and area-average unresolved screens in thumbnails.
- Multiply the photo by each plate’s transmittance in turn. For each plate, blend from white to its ink color by `noise × dotCoverage × grainFactor`. Use stationary, seeded paper grain with a nominal spacing of **1/480 of S** and a deposit multiplier between **0.85 and 1.00**. Grain affects inked areas only. Overlap darkens by multiplication and preserves underlying detail.
- For feed, mix the sharp proof with the mean of half- and full-length backward source taps at weight `0.8 × motion`. Carry the same screen pattern with the feed direction wherever ink is active. At zero noise, this yields a continuous-tone second impression. Registration responds only to noise. The frozen motion vector controls the direction of feed.

**Bounded signature and capture.** Bass increases dot radius by up to **10%**, capped at **0.17 cell**. Mid rotates the registration axis by **0–8°** while preserving plate separation. Treble changes grain spacing from **1/480 to 1/552 of S**, preserving deposit limits. Seed offsets each plate’s screen phase by up to one cell and fixes the grain origin. All four act inside the ink treatment. The screens, registration and grain are independent of clock time. Preview and still evaluate them in the same normalized photo area with the frozen seed and controls.

**Current shader and gaps.** The three-tap prototype already has cobalt and warm-red multiplicative ink, translucent dots, a 60-cell short-side grid, opposed samples and a paper grade. Both inks currently share one screen angle. Blue dot radius grows with luminance, both inks have a minimum radius even on white, and registration has a fixed offset at zero noise. Bands independently generate ink. Its periodic two-sine fiber can form a visible lattice, while its width-based feed mixes the separated samples into the whole frame. Replace those behaviors with tone-dependent plates, dry grain and a common feed echo. Add the final original floor, combined displacement clamp and fingerprint. [Current Risograph shader](../../shaders/risograph.frag)

## Visual boundaries

| Neighboring styles | Distinguishing feature to preserve |
|---|---|
| Static and Tape | Static uses electronic breakup and Tape uses tracking tears. Datamosh copies coherent photographic detail across square seams. Risograph reveals two angled ink screens. |
| Phosphor and Prism | Phosphor leaves luminous persistence and Prism separates optical color channels. Datamosh moves RGB detail together. Risograph separates two absorbing spot inks with a darker overlap. |
| Ripple, Thermal and Chladni | Their signatures are waves, luminance-following isotherms and standing-wave nodes. Datamosh follows a decoder grid. Risograph follows the two fixed screen angles. |
| Bleed, Kaleido and Mosaic | Bleed spreads wet pigment, Kaleido reflects wedges, and Mosaic reduces regions to textured cells. Datamosh transports intact detail within sparse blocks. Risograph preserves continuous photographic detail between dry dots. |

## Acceptance tests to add

Run these as real shader renders. The existing set-one test explicitly requires bands alone to change neutral pixels. Replace that assertion **for these two IDs** with neutral identity plus band diversity at active noise. Move both IDs into the fingerprint-aware contract cases. On eventual selector promotion, update the registry count and run the visible-style response tests. [Set-one tests](../../test/effects/styles_set1_test.dart) · [Shader contract](../../test/effects/shader_contract_test.dart) · [Ambient response](../../test/effects/ambient_response_test.dart) · [Noise visibility](../../test/effects/noise_visibility_test.dart)

| Test name | Pass condition |
|---|---|
| `neutral_bypasses_all_macro_signals` | For each style, sweep bands, seed, time and contextual extremes at `(0, 0.5, 0)`. Require exact source with zero fingerprint and at most one RGB8 code per channel with each fingerprint lane active. |
| `controls_read_independently` | On the existing ramp, checker and stripe fixtures, require noise error above 0.75 at 0.25 and growth of at least 30% at each subsequent step, warmer red–blue balance and higher variance under bright light, and a trail that reverses on both signed axes. |
| `combined_budget_survives_aspect_and_crop` | Test portrait, landscape, square, cover crop and diagonal motion at signature extremes. Bound the Euclidean sampling footprint to `0.05S` plus one pixel of filter tolerance, verify the 45% source floor, and require finite, opaque output. |
| `noise_damage_preserves_the_subject` | At maximum noise alone, retain the set-one limits of ≤20% of pixels changing by more than one code, local luma ≤`1.2 × source + 1` RGB8 code, and zero newly flattened textured 2×2 patches. Keep introduced dark pixels below 3% on the noise-visibility fixtures. |
| `datamosh_transports_intact_blocks` | On a labeled textured edge, recover the full- and half-offset copies within the same selected cells, verify square `S/48` geometry and preserve detail outside the mask at zero motion and neutral light. |
| `datamosh_replays_shutter_prediction` | Freeze during a pan, advance the live clock and seed, then compare preview paint and repeated still renders on identical input and framing. Require byte equality and correct transformed trail direction after rotation or mirroring. |
| `risograph_separates_and_overprints` | White, red, blue and shadow patches verify zero ink on white, correct plate dominance, 60° screen separation, the specified register distances and darker two-ink overlap. |
| `risograph_grain_and_feed_remain_registered` | Advancing time alone changes zero pixels. Reversing motion reverses both impressions together. Changing seed at active noise changes screen or grain phase while keeping the register distance fixed. |
| `styles_remain_distinguishable` | Compare each candidate against all eleven other registered recipes on the same active fixture using the existing pairwise mean RGB difference threshold of **1.5**. Check the cyclist and fruit images at selector size for the defining features. |

## Risks, owner questions and verdicts

| Style | Risk to verify on low-end Android | Verdict |
|---|---|---|
| Datamosh | Combining reconstruction and motion naïvely can require nine image reads per fragment. Reuse shared taps, bypass inactive stages and profile a continuous pan plus a maximum-quality capture. A small or low-texture subject may provide few visible edges for the sparse blocks to carry. | `VERDICT: READY` |
| Risograph | Two angled screens and fine grain can shimmer in a small preview. Re-evaluating the complete print at every feed tap also increases GPU cost. Check a slow pan, thumbnail downsampling and a full-resolution export for stable dots and consistent ink density. | `VERDICT: READY` |

**Open owner questions:** None. The consequential design choices are the single-image reconstruction for Datamosh and the fixed cobalt–vermilion ink pair for Risograph. Both verdicts cover implementation readiness. Visual acceptance and device performance remain unverified.