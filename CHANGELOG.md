# Changelog

What changes in each version of Sonoglitch, newest first, written for the people who use the app. The "Unreleased"
section is filled with every change and becomes the next version on the day it ships.

Numbering: the last number grows with fixes (0.1.1 → 0.1.2), the middle one with new features (→ 0.2.0) and 1.0.0 is
the first regular version. Every version is published on
[GitHub](https://github.com/dferrandizmont/sonoglitch/releases) and TestFlight; Google Play and the App Store receive
several together, so numbers can be skipped. Until now versions were called 0.1.0-alpha.N and 0.2.0-alpha.N: those were
test builds, and 1.0.0 is the first regular version.

## Unreleased

## 1.2.0 · 2026-12-04

- Burst: hold the shutter (or use the Burst action with TalkBack) to take 4 photos in a row, each with its own reading of the room. A ring around the shutter counts the shots, the self-timer works with it, and on the result screen you pick a frame and save it, or save all four. If a save fails you are told how many were saved and Save all retries only the rest. A one-time tip shows the gesture.
- New styles: Mosaic rebuilds the photo with irregular glass tiles and grout lines; Chladni draws sand along the lines of a vibrating plate that follow the sound; Bleed lets ink and colour run out from the edges like wet paint.
- Settings: Sensor response chooses how fast the effect follows the room (Fast, Normal or Slow). Normal keeps the previous behaviour, and it never changes how strong the effect is or when the auto shot fires.
- New screenshots in the README and the store listing show the new styles, the burst, the camera buttons, Import a photo and Settings.
- Fixed (Android): on slower phones the camera screen could run out of memory and close after several minutes left open. The microphone is now read once for loudness and the sound bands, and resumes on its own after another app has used it.

## 1.1.0 · 2026-12-03

- Camera controls: a torch button on cameras that have one (it goes out when you leave the viewfinder, switch camera or take the photo), pinch to zoom with a zoom button that jumps between 1× and 2×, and the saved photo is framed like the zoomed viewfinder.
- Self-timer: a new button next to the zoom cycles off, 3 s and 10 s; with a timer set, the shutter or the volume buttons start a countdown over the viewfinder (press again to cancel), and the photo is taken, and the effect fixed, when it reaches zero. The auto shot ignores the timer.
- Settings: an optional rule-of-thirds grid over the viewfinder, off by default and never saved in the photo.
- Import a photo: a new gallery button next to Settings opens the system photo picker, and the photo you choose gets any style with Noise, Light (which starts at the photo's own brightness) and Movement set by hand; it is saved or shared like a camera photo, never carries sound readings, and the original is never changed.
- Privacy policy of 2026-12-03, updated: it describes importing a photo through the system picker; the photo stays on your device and its metadata is not copied.
- Demo: a "Try a demo" button under the permission button on the first screen shows the effect on a sample picture with simulated sound, light and movement, with no permissions asked and nothing measured or saved; "Use the camera" there goes on to the normal permission request.
- Accessibility: TalkBack and VoiceOver now walk the camera screen from top to bottom and end on the picture, whose actions change the style as a swipe does; the photo on the result screen has a name and a "compare with the original" action; the sliders of Import a photo move five percent per step and are read once; styles, titles and the back button are announced without repeats; keyboard focus outlines selected styles without dimming their text; quiet grey text is a little lighter for contrast, and the style bar fits narrow screens with the largest text.

## 1.0.1 · 2026-12-03

- Fixed: the camera and microphone permission button could stay on a spinner on first launch.
- Privacy policy (2026-12-03): support replies now go out through Cloudflare Email Sending, with no tracking; Resend and Brevo are no longer used.
- Sonoglitch is now available on Google Play.
- Website: the APK on GitHub and Google Play sit side by side in the Android downloads.

## 1.0.0 · 2026-11-23

- Sonoglitch now has a new Google Play listing and Android package (`es.sonoglitch.android`) and is in an open test that anyone can join from the Play listing. Anyone using the old test app or an older GitHub APK installs the new one and uninstalls the old one; photos stay in the gallery and only settings are lost. Play and GitHub builds keep sharing one signature.
- Website: soft animations on the home page (the cover locks on like a viewfinder, live meters, and three small scenes in Features: the three readings bending the picture in turn, the photo sliding in bands to the sound level, and the shot settling into the gallery strip), all off with "reduce motion".
- Privacy policy (20 November 2026): support replies are now sent through Resend, with open and click tracking turned off (no tracking pixel, links left unchanged); Resend keeps a copy of each reply and its sending log for 30 days. Brevo, which added a tracking pixel and rewrote links, was only ever used for the owner's test emails; the policy explains what remains there and when it is deleted.
- Privacy policy: it now says what happens when you email support (which services carry the message and the reply, and your rights), and the contact address is sonoglitch@mainshai.com.
- Website: shorter cover text, correct descriptions of the screenshots, the effect and the original photo side by side, a shorter quality card with the export sizes moved to the FAQ, a navigation that shows every section on a phone, a button to pause the animations, and a privacy page with a table of contents whose tables read well on a phone.

## 0.2.0-alpha.6 · 2026-11-08

- The viewfinder prepares its frames in the background, which should keep it smoother on mid-range phones, and the motion sensors read less often while the phone is still, to save battery.
- After taking a photo you can try it in the other styles and keep the one you like: a row of small previews under the photo changes the style before you save or share it.
- Sonoglitch will not be published on F-Droid: get it from the Google Play closed test or as an APK on GitHub.

## 0.2.0-alpha.5 · 2026-11-03

- Sonoglitch is in closed testing on Google Play; anyone can join through the sonoglitch-testers group (see the README or the website).
- The Google Play build and the GitHub APK are signed with the same key from this version on, so you can move from one to the other without uninstalling. The app itself does not change.

## 0.2.0-alpha.4 · 2026-11-01

- New screenshots in the README and the store listing, taken with the real effects on photos by the developer.
- In Spanish, the photo screen says "alto", "medio" and "bajo" for noise and movement (it said "alta", "media" and "baja", which only agree with light).
- Prism, Static and Tape are much easier to recognise at high noise and movement: Prism tints the torn bands with colour, Static adds snow to them, and Tape adds worn-videotape streaks, dropout dashes, colour bleed and a skewed bottom edge, and all three show stronger colour splits, also on calm scenes such as a striped lighthouse.

## 0.2.0-alpha.3 · 2026-10-31

- The README and the contributing guide follow the common layout of the family of apps: the README is shorter, and the build, the diagnostics, the checks and the project layout move to the contributing guide.
- The privacy policy is now also available in Spanish.
- New website at https://sonoglitch.mainshai.com, in English and Spanish, with the full privacy policy. The old address on GitHub Pages redirects to it.
- The before-and-after screenshot of the README and the website now shows the original photo; it was a copy of the result screenshot.

## 0.2.0-alpha.2 · 2026-10-29

- Volume up and down take the photo on Android (Settings > Volume buttons).
- The first-run camera tip shows its full text at large font sizes and scrolls when space is limited.
- Photo measurement labels stay on one line on narrow screens, including with large text.
- The "Shared." message no longer appears when you close the share sheet without sending the picture.
- Permission warnings appear only after a permission request is denied.
- Android starts with a dark splash in both light and dark system modes.
- Spanish settings use the translated layout names consistently.
- Photo actions, readings and the style picker stay readable with large text and on small screens.
- Onboarding and photo actions have larger touch targets; viewfinder controls retain a 48 dp hit area around their compact icons.

## 0.1.0-alpha.21 · 2026-10-27

- The glitch loader now sits over the photo area while a picture is processed, so it stays in view when the controls below are scrolled.

## 0.1.0-alpha.20 · 2026-10-27

- A Readings selector for the Sound strip and the Poster: full (numbers and square ladders), numbers only, or hidden. The photo ID stays in every mode and the last choice is remembered.
- A glitch loader (a row of square cells with a chromatic fringe) replaces the round spinner while a photo is processed; it stays still when reduced motion is on.

## 0.1.0-alpha.19 · 2026-10-27

- Website regenerated from the updated privacy policy; iOS project uses the `es.sonoglitch.app` bundle id.

## 0.1.0-alpha.18 · 2026-10-27

- The application id is now `es.sonoglitch.app`, ready for Google Play. Older alpha builds with the previous id are separate apps and do not update to this one.
- Store descriptions rewritten for the per-shot signature and the contextual signals; the privacy policy now covers the compass, barometer and clock.

## 0.1.0-alpha.16 · 2026-10-27

- Each shot now also carries the moment and the place: the time of day (cold night, warm evening), the date and moon phase, the compass heading, the rhythm of the place, the spectral tilt of the sound (dark and bassy versus bright and hissy) and how colourful the scene is nudge the six styles within the same bounded distortion budget. They never replace noise, light or motion, nothing is stored or sent, and a place without a beat or a compass simply adds nothing.

- Phosphor, Ripple, Thermal, Static, Tape and Prism skip canvases smaller than one pixel.

## 0.1.0-alpha.15 · 2026-10-27

- Every photo gets its own signature: a random seed fixed per shot plus the three sound bands (bass, mid, treble) reshape the pattern of all six styles within a bounded distortion budget, so the subject stays recognisable and no two shots repeat the same layout. A tiny per-shot micro-fingerprint (at most one 8-bit code value per channel) is added to the final pixels.
- An 8-character photo ID such as `A3F9-17C2` is printed discreetly on the Sound strip and the Poster. It is a visual reference, not a global identifier; nothing is stored or sent.
- Optional context line (Settings, off by default) with the date and time, moon phase, compass heading and pressure of the shot on the Sound strip and Poster; read once at the shutter and kept in memory only.

- The watermark is a glitch wordmark like the project banner; the Sound strip and Poster are redesigned with square cells, spectrum ladders and a print palette.

## 0.1.0-alpha.14 · 2026-10-26

- A new look: squarer, instrument-like controls (4 dp corners instead of pills), one segmented style bar with the style name and a counter, segmented violet, warm and cyan meters, a shutter with a thin chromatic fringe, calmer sheets with numbered style rows, and a result screen with a single primary action (Save) and quiet square option tiles. The result photo area uses the app background instead of pure black.
- Keyboard and D-pad focus with a visible focus state on the viewfinder controls; the help sheet follows the reduced-motion setting.

- The selected style row and its press feedback were painted behind the sheet background.
- The style counter and unlit meter segments had too little contrast over bright scenes.

## 0.1.0-alpha.13 · 2026-10-26

- Cleaner viewfinder: one style button with previous and next arrows that opens a sheet with every style described in one line (and the Random and Match this place actions), the three level meters as a card that opens a "How it works" sheet, and a first-run hint. Nothing overlaps from 320x568 up, and every control is at least 48 dp.
- "Moment" is now "Auto shot" ("Disparo auto"), with a plain explanation: it takes the photo on a loud sound or a sudden movement. The count badge and the notice that covered the result buttons are gone; the triple tap on the image opens diagnostics only in debug builds.
- The result screen explains each layout and has larger controls; Settings is grouped into Camera and Troubleshooting and scrolls lighter.
- The "Free" badge is removed from the styles screen.
- Less background work: the native camera preview is paused when another screen covers the viewfinder, frame conversion no longer allocates per pixel, the diagnostics panel refreshes four times per second, the microphone shuts down off the main thread, and the animation clock stops while a sheet is open.

- Settings switches (watermark, Auto shot, Diagnostics) did not redraw after a tap, so a second tap could repeat the same value.
- The selected style tile now moves when another style is chosen on the styles screen.

## 0.1.0-alpha.12 · 2026-10-26

- An optional "Support the project" row in Settings, linking to Ko-fi, in the F-Droid and GitHub builds. The Google Play build is made without it and stays free of donation links.
- Releasing guide (`docs/RELEASING.md`), the F-Droid build recipe and the GitHub funding button.

## 0.1.0-alpha.11 · 2026-10-26

- Security reporting policy and a code of conduct.
- Weekly grouped minor/patch dependency update pull requests for GitHub Actions and Dart packages.
- iOS status and Mac/device validation checklist.

- The minimum Android version is now API 29 (Android 10).
- The project licence is now Apache-2.0, replacing GPL-3.0-or-later.
- Refreshed setup and architecture documentation for ambient-light blending, noise baseline/bursts, manual controls, camera lifecycle and temporary-file cleanup.
- Raised the iOS deployment target to 16.0, enabled camera/microphone permission handling and described the photo-library access needed to save into the Sonoglitch album. iOS build and device validation are still pending.
- Refreshed the public documentation: the README, the contributing guide and the Android store metadata now describe the six selectable styles, the measured frequency bands, the motion sources, the export options, the signing setup and the Apache-2.0 licence.

- The documentation and the store metadata announced twelve styles and the changelog said nine: six styles are selectable in the app (Static, Tape, Phosphor, Ripple, Thermal and Prism), and the other recipes are registered but not offered yet.
- The three frequency bands are measured in memory and printed in the export layouts, but the selectable styles do not read them, so they do not change the effect of a photo. Moment mode fires when the sound crosses a threshold after a quiet period, not at the loudest peak of a clip.
- The 24-megapixel cap of the export applies to the cropped picture: the sound strip and the poster add a band or a frame, so the exported file can be slightly larger.

## 0.1.0-alpha.1 · 2026-10-24

First test version.

- Portrait camera viewfinder with a live fragment-shader effect and front/back camera switching.
- Smoothed microphone volume, camera-image brightness and gravity-removed phone acceleration inputs; captures use the preceding 1.5-second mean.
- Three free styles: Static, Tape and Prism.
- Separate still capture with orientation handling and a processed-image longest-side limit of 2048 pixels.
- PNG exports in original aspect ratio, centered square and centered 4:5 portrait formats.
- Gallery saving, system sharing and an optional watermark controlled in Settings.
- Camera/microphone onboarding, including continuation without microphone access.
- English and Spanish interface text and persisted watermark/diagnostics preferences.
- Triple-tap diagnostics panel, JSON reports, local rotating technical logs and user-initiated diagnostic sharing.
- Local processing without accounts, ads or app network requests; audio is never recorded or saved.
