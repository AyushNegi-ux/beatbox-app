# BeatBox (Flutter) — 320kbps Music Streaming & Offline APK

A Spotify-inspired Android music streaming app built with **Flutter**, **`just_audio`**, and **JioSaavn's direct `api.php` + DES-ECB decryption** (the same technique used by [cyberboysumanjay/JioSaavnAPI](https://github.com/cyberboysumanjay/JioSaavnAPI)), running directly on-device with no external backend or API keys required.

## Features
- **320kbps Direct Streaming:** Searches and streams Bollywood, Hindi, Punjabi, and English songs directly from JioSaavn.
- **Offline Downloads:** Download any song to your phone and play it from the **Offline** tab without internet.
- **Custom BeatBox Logo & Icon:** Glowing green equalizer branding and Android launcher icon.
- **Liked Songs:** Saved locally with `shared_preferences`.

## Building the APK (via GitHub Actions)
1. Push this repo to GitHub (`main` branch).
2. Open the **Actions** tab and download **BeatBox-Flutter-APK** (`app-release.apk`).
