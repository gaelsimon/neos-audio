# Neos

A native app for controlling Denon and Marantz HEOS speakers from your Mac, iPhone and iPad. Built with SwiftUI. No third-party dependencies. Open source, MIT licensed.

[![App Store](https://img.shields.io/badge/App%20Store-Neos%20Audio-0d96f6?style=for-the-badge&logo=appstore&logoColor=white)](https://apps.apple.com/app/neos-audio/id6823660859)
[![Download](https://img.shields.io/github/v/release/gaelsimon/neos-audio?label=Download&style=for-the-badge&logo=apple&logoColor=white)](https://github.com/gaelsimon/neos-audio/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg?style=for-the-badge)](LICENSE)
[![CI](https://img.shields.io/github/actions/workflow/status/gaelsimon/neos-audio/ci.yml?branch=main&style=for-the-badge&label=CI)](https://github.com/gaelsimon/neos-audio/actions/workflows/ci.yml)
[![Support on Ko-fi](https://img.shields.io/badge/Ko--fi-Support%20Neos-ff5e5b?style=for-the-badge&logo=ko-fi&logoColor=white)](https://ko-fi.com/galela)

![Neos Home](site/images/home.jpg)

![Neos Now Playing](site/images/now-playing.jpg)

![An album from a local music server](site/images/nas-album.jpg)

![Neos Search](site/images/search.jpg)

![Neos on iPhone](site/images/iphone.jpg)

## Why?

I spend most of my day at my computer, and I got tired of reaching for my phone every time I wanted to skip a track or browse my Tidal library on my Marantz speaker. There's no official HEOS app for Mac, so I built one.

Using the Tidal desktop app with HEOS isn't great either. It only supports Tidal Connect, which means no queue management, no browse integration, and you can't mix in radio stations or local music. With Neos I can jump from a Tidal album to a TuneIn radio station to a SoundCloud mix to a FLAC from my NAS, all from the same place.

- **Lives in your menu bar** - always one click away, never in the way.
- **Fast** - reconnects to your last speaker as soon as it opens.
- **All your music in one place** - switch between Tidal, SoundCloud, TuneIn, Deezer, and local music without changing apps.
- **Audio quality info** - shows what's actually playing: bit depth, sample rate, and codec (e.g. "16-bit / 44.1 kHz FLAC").
- **Native macOS** - SwiftUI, no Electron, no web wrapper.

## Features

- Play, pause, skip, previous with seekable progress bar
- Shuffle and repeat modes
- Volume slider with mute, dB readout, and hardware volume limit
- Home screen with recently played, favorites, and quick access to your services
- Browse music sources with infinite scroll, a clickable path, and Back/Forward that keeps your scroll position
- Search across services with category filters (tracks, artists, albums)
- Local music servers (MinimServer and other DLNA servers) with search, and album covers where the server provides them; hide a server, or keep it out of search, from Settings
- Switch your amp's inputs
- Group speakers with a click, move them all with one volume that keeps their balance, and name a group to get it back later; a stereo pair shows as one speaker
- Add your own radio stations by URL, with custom artwork
- Full-screen Now Playing view with album art and queue panel
- Click an artist or album name to jump to their page
- Open a track, album, or station in its own service, or copy its link, where the service has a public page for it
- Automatic speaker discovery on your local network, and reconnection after sleep or a network change
- Power on/off your receiver
- HEOS account sign-in for favorites across devices
- Menu bar player with playback controls, volume, your favorites and your history

## Tested With

Neos has been primarily tested with **Tidal**, **SoundCloud**, **TuneIn**, and **local music** (USB / NAS). Deezer works but has had less testing. Other HEOS-supported services (Amazon Music, Pandora, Napster, etc.) should work through the standard HEOS protocol but haven't been tested yet. Spotify is not one of them: on HEOS it plays through Spotify Connect, from the Spotify app. Feedback welcome.

## Download

**Requires** macOS 14.0 (Sonoma) or later and a Denon or Marantz speaker with HEOS built-in, on the same network.

The easiest way is the [Mac App Store](https://apps.apple.com/app/neos-audio/id6823660859), where it is listed as Neos Audio and updates itself. App Store updates can land a few days after a GitHub release, while Apple reviews them.

Or install the DMG:

1. Download the latest DMG from [Releases](https://github.com/gaelsimon/neos-audio/releases/latest)
2. Open the DMG and drag Neos to your Applications folder
3. Launch Neos - it appears in your menu bar
4. Your speaker should be discovered automatically

The DMG is signed with a Developer ID and notarized by Apple, so macOS opens it like any other app downloaded from the internet. Versions before 1.7.3 were unsigned and needed a right-click → **Open** on first launch.

### iPhone and iPad

**Requires** iOS 18 or later. Get it on the [App Store](https://apps.apple.com/app/neos-audio/id6823660859), the same listing as the Mac app.

## How It Works

Neos talks directly to your speaker over the local network. No cloud, no internet required for playback.

| Protocol | Port | Purpose |
|----------|------|---------|
| HEOS CLI | TCP 1255 | Commands, events, browsing |
| UPnP AVTransport | HTTP 60006 | Seek, position, track metadata |
| UPnP ACT Denon | HTTP 60006 | Hardware volume limit |
| AVR Telnet | TCP 23 | Power on/off |
| SSDP | UDP 1900 | Speaker discovery |

One feature does leave your network. SoundCloud never reports a track's public address over HEOS, so opening or copying a SoundCloud link fetches the track's public embed page to read it, sending the track id and nothing else. No account, no API key. Every other link is built from identifiers the speaker already gave Neos.

## Built With

Swift and SwiftUI. Only Apple frameworks (Network.framework, Foundation, Security). No Combine, async/await throughout.

The HEOS protocol layer lives in its own package, [swift-heos](https://github.com/gaelsimon/swift-heos), so other projects can use it.

## Known Limitations

- Multi-room and stereo pairs are only tested by users, since I have a single speaker
- Some music services beyond Tidal/SoundCloud/TuneIn/Deezer are untested

### About the HEOS protocol

Neos uses the public [HEOS CLI protocol](https://rn.dmglobal.com/usmodel/HEOS_CLI_ProtocolSpecification-Version-1.17.pdf), which is what Denon documents for third-party integrations. It works well for playback, browsing, and queue management, but it has limits. Some features available in the official HEOS iOS app (like "Go to Artist" on a non-playing queue track, or adding to a Tidal playlist) use a separate proprietary protocol that isn't publicly documented. Neos works around some of these gaps (e.g. searching for the artist instead), but a few things just aren't possible with the public API.

## Building from Source

```bash
brew install xcodegen swiftlint
xcodegen generate
open Neos.xcodeproj
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for architecture, protocol details, and how to run the test suite.

## Contributing

Bug reports, test results from speakers I can't test against, and PRs are all welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) to get started.

## Support

If you find Neos useful, consider supporting its development:

[Buy me a coffee on Ko-fi](https://ko-fi.com/galela)

## License

[MIT](LICENSE) © 2025-2026 Gael Simon
