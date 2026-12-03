# Privacy policy

*Last updated: 2026-12-03 · Applies to Sonoglitch (all versions).*

Courtesy translation. The Spanish version of this policy is the one that applies.

Sonoglitch is a camera app that distorts photos according to the sound level, the light and the movement around you. It is free, open source software and it works entirely on your device.

## What the app does with your data

| Data | Why | Where it goes |
| --- | --- | --- |
| Camera image | Live preview with the effect and taking the photo | Stays on your device. While you work on a photo, temporary files may exist in the app's private cache (no other app can read them) until the system clears it or you uninstall the app. Photos are saved to your gallery only when you tap Save. |
| Microphone | Only numbers are measured, in memory, to drive the effect: the **volume level** and the energy of **three frequency bands** (bass, mid, treble) | **No audio is recorded, stored or sent.** The microphone's audio buffers are processed in memory only to compute the volume and the three band energies and are then discarded; only the resulting numbers are kept, briefly. |
| Motion sensors (accelerometer and gyroscope) | Measure how much the phone moves and turns | Used in memory. Readings can appear in the local diagnostics log as plain numbers (see *Diagnostics*); never sent. |
| Image analysis | Brightness, how colourful the scene is, and the difference between consecutive small camera frames, computed to drive the effect | Used in memory. Brightness and movement readings can appear in the local diagnostics log as plain numbers; never sent. |
| Compass (magnetometer) and barometer | The direction the phone faces gives a small variation of the effect; the optional context line can also print the heading and the air pressure of a photo | Read in memory around the moment of the shot, never stored, logged or sent. The compass is approximate and magnetic; there is no location lookup. |
| Clock and calendar | The time of day, the date and the moon phase give a small variation of the effect; the optional context line (off by default) can print them on the exported picture | Computed in memory from the system clock. Only what you choose to export is written into the picture you save or share. |
| Photo gallery | Saves the photo you choose to save and, if you import a photo, opens the photo you pick in the system picker | Written to your gallery only when you tap Save. When you import, the system picker gives the app only the photo you pick; it is processed on your device, never sent anywhere, and the original is not changed. To read it, a temporary copy is created in the app's private cache; the app deletes it as soon as it has been read or, if it cannot, it stays like the other temporary files in the cache (see *Camera image*). The app does not use the location of the imported photo or copy its metadata (such as location or date) into the photo you save or share. |

## What the app does not do

- It has no accounts, no ads, no analytics and no trackers.
- Release builds do not declare the Android `INTERNET` permission, so the app has no network access. (Debug and profile builds made by developers include it, as Flutter requires for its tooling.)
- On Android it asks for no storage permission: photos are saved through the system media store, and the app does not read other apps' files, except the photo you pick yourself to import. On iOS the system asks for access to your photo library so the app can save into its own album; importing does not use that access: the system picker gives the app only the photo you pick.
- On Android, its data is excluded from device and cloud backups.
- It does not share data with anyone. When you tap Share, the photo is handed to the app you choose through the system share sheet; from then on that app's own privacy policy applies.

## Diagnostics

The app keeps a small text log in its private storage on your device: technical events, timings, errors and the numeric readings shown in the diagnostics panel (volume level, brightness, movement as plain numbers), plus the device model and Android version. It never contains audio or photos. It is shared only if you tap *Share logs* or *Copy report* and send it yourself. You can remove it by clearing the app's storage or uninstalling the app.

## Optional links

The GitHub releases show an optional "Support the project" link to a Ko-fi page; the Google Play build has none. Tapping it opens the link in another app on your device, normally your browser. Nothing is sent by the app itself, and the app does not know whether you donate.

## If you email us

The app sends nothing. The data controller is Daniel Mont Ferrandiz (DanielMF), Spain. If you write to [sonoglitch@mainshai.com](mailto:sonoglitch@mainshai.com), we use your email address, your name if you give it and what you tell us (including anything you attach, such as a diagnostics report) to answer you and deal with your question. If you exercise a data protection right, we process your request to meet our obligations under the GDPR (Art. 6(1)(c)). If we need to keep a conversation for a legal claim, we do so for as long as necessary for our legitimate interest in establishing, exercising or defending that claim (Art. 6(1)(f)). These providers take part along the way:

- **Cloudflare** (Cloudflare, Inc., United States) receives your message at our domain and forwards it straight away to our mailbox, and it also sends our replies. It does not keep the messages once they are delivered, but it does keep a technical log of each forwarded message and each reply (sender, recipient, subject, date, authentication checks and delivery result). We can look at that log for 30 days; Cloudflare does not publish how long it keeps it or whether it can be deleted sooner. If you ask us to delete your data, we will also pass the request on to Cloudflare and tell you the result. Cloudflare also processes the email in the United States.
- **Google** (Gmail; Google Ireland Limited) is the mailbox where we read your message, store our replies and keep the conversation. Google may also process this data in the United States.
- **Proton** (Proton AG, Switzerland) keeps a copy of the messages we receive, as a backup. We do not reply from it.

We do not add invisible images to our replies, or links that record whether you open them or tap them, and, according to its documentation, neither does Cloudflare.

For ordinary enquiries, we rely on our legitimate interest in replying. We do not add your address to a mailing list. We keep the conversation in Gmail (and in the mail program on our computer, which syncs with Gmail) and the copy in Proton for at most one year from the last message of the conversation, unless we need to keep them longer to deal with a complaint or claim. We run a clean-up every three months, and each time we delete whatever would reach one year before the next one. If we stop using any of those services, we delete whatever is in it. If you ask us to delete your messages sooner and the right to erasure applies, we delete them from all of them. If we need to keep any data, we will explain what we keep and why.

Until 20 November 2026 this policy said that we sent replies through Brevo (Sendinblue SAS, France) and, from 20 November to 3 December 2026, through Resend (Plus Five Five, Inc., United States). Neither was ever used to send a reply to anyone who wrote to us, only our own test emails. We no longer use either of them for this email, we have deleted what Brevo held and we have closed its account.

Cloudflare and Google may process data in the United States. Cloudflare, Inc. and Google LLC take part in the EU-US Data Privacy Framework (adequacy decision of the European Commission of 10 July 2023); Cloudflare's data processing agreement also includes standard contractual clauses. Proton is in Switzerland, which has an adequacy decision from the European Commission.

You can email sonoglitch@mainshai.com to access or correct your data, request erasure or restriction of processing, or object to processing based on our legitimate interests. You can also complain to the Spanish data protection authority (Agencia Española de Protección de Datos).

If you open an issue on GitHub, what you write is public and GitHub's privacy policy applies.

## Children

The app does not collect personal data from anyone, including children.

## Changes and contact

Changes to this policy will appear in this file and in the release notes. If you have questions, email [sonoglitch@mainshai.com](mailto:sonoglitch@mainshai.com) or [open an issue on GitHub](https://github.com/dferrandizmont/sonoglitch/issues).
