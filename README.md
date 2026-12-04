**English** · [Español](README.es.md)

<p align="center">
  <img src="docs/readme/header.png" alt="Sonoglitch: a camera shaped by sound, light and motion" width="1024">
</p>

# Sonoglitch

[![Code: Apache-2.0](https://img.shields.io/badge/Code-Apache--2.0-6E5AA8)](LICENSE)
[![Version](https://img.shields.io/github/v/release/dferrandizmont/sonoglitch?include_prereleases&label=version&color=6E5AA8)](https://github.com/dferrandizmont/sonoglitch/releases)
[![Downloads](https://img.shields.io/github/downloads/dferrandizmont/sonoglitch/total?label=downloads&color=6E5AA8)](https://github.com/dferrandizmont/sonoglitch/releases)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-Buy_me_a_coffee-FF5E5B?logo=kofi&logoColor=white)](https://ko-fi.com/danielmfdev)

Sonoglitch is a free, open source camera app that lets the surroundings shape a
photo. The sound level of the microphone, the light of the place and the
movement of the scene and of the phone drive a live fragment shader: nine styles
turn those three readings into digital tearing, tape noise, phosphor glow,
ripples, heat maps, prism dispersion, glass tiles, vibrating sand or running ink. Take a still, choose a crop and a
layout, then save it to the gallery or share it.

**Free · No ads · No account · Works offline · Open source**

## Download

<p>
  <a href="https://play.google.com/store/apps/details?id=es.sonoglitch.android"><img src="https://img.shields.io/badge/Google_Play-Get_it-414141?logo=googleplay&amp;style=for-the-badge" alt="Get it on Google Play"></a>
  <a href="https://github.com/dferrandizmont/sonoglitch/releases"><img src="https://img.shields.io/badge/Available_on-GitHub-181717?logo=github&amp;style=for-the-badge" alt="Available on GitHub"></a>
</p>

Android 10 (API 29) or newer; on Google Play and as an APK on
GitHub; iOS is not released yet. Camera behaviour and performance may vary by
device.

<details>
<summary>Install the APK from GitHub</summary>

1. Open the [releases page](https://github.com/dferrandizmont/sonoglitch/releases) and pick the newest release.
2. Download `sonoglitch-<version>.apk` and its `.sha256` file.
3. Check the APK before installing it: `sha256sum -c sonoglitch-<version>.apk.sha256` on Linux, `shasum -a 256 -c sonoglitch-<version>.apk.sha256` on macOS, or `Get-FileHash sonoglitch-<version>.apk -Algorithm SHA256` on Windows compared with the hash in the `.sha256` file.
4. Install it on your phone, allowing unknown apps.
5. Check the version in **Settings > About**.

The GitHub APK and the Play app share one signature from 1.0.0 on, so either updates the other. Builds older than 1.0.0 (and the old Play test app) use the old package (es.sonoglitch.app): install the new one and uninstall the old one; only settings are lost, your photos stay in the gallery.
</details>

## Screenshots

<p>
  <a href="docs/readme/en/01-prism-live.png"><img src="docs/readme/en/01-prism-live.png" width="19%" alt="Live viewfinder with the Prism style over fireworks, with the torch, zoom and self-timer buttons on the side"></a>
  <a href="docs/readme/en/02-mosaic-live.png"><img src="docs/readme/en/02-mosaic-live.png" width="19%" alt="Live viewfinder with the Mosaic style, glass tiles over a colourful graffiti wall, with the thirds grid on"></a>
  <a href="docs/readme/en/03-chladni-live.png"><img src="docs/readme/en/03-chladni-live.png" width="19%" alt="Live viewfinder with the Chladni style, lines of sand over a lighthouse"></a>
  <a href="docs/readme/en/04-bleed-live.png"><img src="docs/readme/en/04-bleed-live.png" width="19%" alt="Live viewfinder with the Bleed style, ink and colour running from the edges of hanging umbrellas"></a>
  <a href="docs/readme/en/05-burst-live.png"><img src="docs/readme/en/05-burst-live.png" width="19%" alt="Viewfinder during a burst of a running dog: a ring around the shutter counts the photos, with the 3 s self-timer set"></a>
</p>

Tap a screenshot to enlarge it.

<details>
<summary>More screenshots</summary>

<p>
  <a href="docs/readme/en/06-result-burst.png"><img src="docs/readme/en/06-result-burst.png" width="19%" alt="Result screen of a burst of a running dog with the four frames to choose from and the Save all button"></a>
  <a href="docs/readme/en/07-result-sound-strip.png"><img src="docs/readme/en/07-result-sound-strip.png" width="19%" alt="Result screen with the Sound strip layout: under the photo, a band with the sound, light and movement readings and the spectrum"></a>
  <a href="docs/readme/en/08-landscape-result.png"><img src="docs/readme/en/08-landscape-result.png" width="19%" alt="Result of a landscape photo with the Bleed style and the Sound strip layout"></a>
  <a href="docs/readme/en/09-settings.png"><img src="docs/readme/en/09-settings.png" width="19%" alt="Settings with Photo quality, Intensity and Sensor response"></a>
  <a href="docs/readme/en/10-import-photo.png"><img src="docs/readme/en/10-import-photo.png" width="19%" alt="Import photo screen with a gallery photo, the Noise, Light and Movement sliders and the style row"></a>
</p>
</details>

## Features

Noise sets the strength of the disturbance, light the tone and the contrast, and
motion how much the picture moves and the trails it leaves. Every style uses
those three readings in its own way, and the effect stays bounded, so the
subject is still recognisable.

- **Nine styles.** Static, Tape, Phosphor, Chladni, Ripple, Thermal, Bleed, Mosaic and Prism.
- **Live viewfinder.** The effect is already on the picture; the style button or a swipe changes it. The style sheet also offers **Random** and **Match this place**, which picks a style for the ambience and tells you why.
- **Auto shot and burst.** The camera takes the photo when the sound crosses a threshold after a quiet second, or when the scene jumps. Hold the shutter for a burst of four photos, each with its own reading of the place, and pick one or save all. On Android the volume buttons can also take the photo (Settings > Volume buttons).
- **Three export layouts.** The picture alone, a sound strip with the measured values, or a poster with the style name.
- **Four crops.** The original ratio, a centred 1:1 square, a centred 4:5 portrait and a 9:16 story.
- **Three quality tiers.** Standard (up to 2048 px on the long side), High (up to 4096 px) and Maximum (up to the native size of the sensor), subject to the size of the original and to the limits of the device.
- **PNG or JPEG.** Saved to the gallery or shared through the system share sheet. Press and hold the photo to compare it with the original.

<details>
<summary>More about the quality limits</summary>

The 24-megapixel cap applies to the cropped picture: the sound strip adds a band
under it and the poster a frame and a caption, so the exported file can be
slightly larger.
</details>

## Privacy

The app reads only the microphone volume level and the energy of three frequency
bands, in memory: audio is never recorded, stored or transmitted. The
processing is local, with no accounts, no ads, no analytics and no servers.

[Privacy policy](https://sonoglitch.mainshai.com/privacy/) · Website: [sonoglitch.mainshai.com](https://sonoglitch.mainshai.com/) · Support: **sonoglitch@mainshai.com**.

## What's new

**1.2.0** (2026-12-04): hold the shutter for a burst of four photos and pick the best or save them all; three new
styles, Mosaic, Chladni and Bleed; a Sensor response setting that chooses how fast the effect follows the place; and on
Android the camera screen no longer runs out of memory on slower phones.

**1.1.0** (2026-12-03): a torch, pinch and 1×/2× zoom, a 3 or 10 s self-timer and an optional thirds grid on the
camera; import a photo from your gallery and give it any style; a demo that shows the effect with no permissions; and a
full accessibility pass for TalkBack and VoiceOver.

**1.0.1** (2026-12-03): the camera and microphone permission button no longer stays on a spinner on first
launch, and support replies now go out without any tracking (privacy policy of 2026-12-03).

**1.0.0** (2026-11-23): Sonoglitch moves to a new Google Play listing and Android package (`es.sonoglitch.android`),
in an open test anyone can join. If you have the old test app or an older APK, install the new one and uninstall the
old one: photos stay in the gallery, only settings are lost.

See [CHANGELOG.md](CHANGELOG.md) or the [releases](https://github.com/dferrandizmont/sonoglitch/releases).

## Contributing

Bug reports, ideas and translations are welcome. How to build, test and
contribute: [CONTRIBUTING.md](CONTRIBUTING.md).

The GitHub builds include an optional [Ko-fi](https://ko-fi.com/danielmfdev)
link in Settings; the Google Play build has none, because Play does not allow
donations outside its own billing.

## License

Sonoglitch is licensed under [Apache-2.0](LICENSE). Contributions use the same
license.
