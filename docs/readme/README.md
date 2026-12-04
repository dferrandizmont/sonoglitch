# Images of the README and of the website

This folder holds the pictures used by [README.md](../../README.md),
[README.es.md](../../README.es.md) and the website (`web/`).

| File | Use |
| --- | --- |
| `header.png` | The banner at the top of both READMEs, 1024 px wide |
| `icon-512.png` | The app icon, 512 px square |
| `og.png` | The source of the English Open Graph image of the website (`web/assets/og/en.png`) |
| `en/NN-*.png`, `es/NN-*.png` | The screenshots of each README, 1080x2400, in the order listed below |

The banner, the icon and the Open Graph image are made by
`tool/readme/make_banner.py` (Pillow required).

## The screenshots

| Name | What it shows |
| --- | --- |
| `01-prism-live.png` | The live viewfinder with the Prism style, with the torch, zoom and self-timer buttons on the side |
| `02-mosaic-live.png` | The live viewfinder with the Mosaic style and the thirds grid on |
| `03-chladni-live.png` | The live viewfinder with the Chladni style |
| `04-bleed-live.png` | The live viewfinder with the Bleed style |
| `05-burst-live.png` | The viewfinder during a burst: the ring around the shutter counts the photos, with the 3 s self-timer set |
| `06-result-burst.png` | The result screen of a burst: the four frames to pick from and Save all |
| `07-result-sound-strip.png` | The result screen with the Sound strip layout: the readings and the spectrum under the picture |
| `08-landscape-result.png` | The result of a photo taken in horizontal, with the Bleed style and the Sound strip layout (the Spanish one uses Poster) |
| `09-settings.png` | The top of Settings, with Intensity and Sensor response |
| `10-import-photo.png` | Import photo: a gallery photo with the Noise, Light and Movement sliders and the style row |

The Google Play set is `01` to `07` and `10` (Google Play accepts 8); `08` and
`09` are only in the READMEs.

## How the current screenshots were made

The screenshots of `en/` and `es/` were taken on the Android emulator
(1080x2400, demo status bar) with the screenshot build and its photo source
(see [RELEASING.md](../RELEASING.md)), with the app in English and in
Spanish. The effects are the real ones; the scenes are photos taken by the
developer or from Unsplash (credits in [CREDITS.md](../store/CREDITS.md)), and the noise, light and motion readings are demo values. The originals stay outside the repository
(`.local/capturas/fuentes/`), with the bottom of the fireworks photo cropped
to remove advertising.

| Shots | Photo | Style |
| --- | --- | --- |
| 01 | Fireworks over a stadium | Prism |
| 02 | Colourful graffiti wall (Unsplash, centre crop) | Mosaic |
| 03 | Lighthouse at dusk with the moon | Chladni |
| 04 | Hanging umbrellas against the sky (Unsplash) | Bleed |
| 05 and 06 | Dog running on the beach (Unsplash) | Prism |
| 08 and 10 | Sea view from a hotel (horizontal) | Bleed (10 shows Mosaic in the import editor) |
| 07 | Correfoc devil among sparks | Phosphor |

The 1.2.0 set was taken on the Android emulator with the demo readings of the
Lively preset (Intense for 03 and 08; custom values for 04 with 0.95 noise and 0.85 light, and for 05 and 06 with 0.90 noise) and microphone permission denied, so
that the system does not show the microphone indicator in the status bar. The
torch and the zoom button only exist on a camera that has them, so that build
was compiled with a local, uncommitted change that makes the photo source
claim a torch and a 1x to 8x zoom; the preview does not zoom.

The Google Play images are generated from them into `docs/store/` (not
published) with the `store_shots.py` tool of the shared README template.

## How to regenerate them

1. Build and install the screenshot build, push the photo source and set the
   demo status bar as described in [RELEASING.md](../RELEASING.md)
   ("Screenshot build").
2. Take the screenshots on the emulator in English and in Spanish, with the
   names of the table above, and save them in `en/` and `es/`. Keep the raw
   captures and the original photos in `.local/capturas/`, which git ignores.
3. Regenerate the Google Play images of `docs/store/` with `store_shots.py`
   and `docs/store/shots.json`.
4. Regenerate and deploy the website, which reads these screenshots.
