# ScreenRelay

A free, open-source iOS app for streaming your iPhone or iPad screen over **SRT** or **RTMP**. Built for mobile game streamers who want the phone's screen as a clean feed into OBS (or straight to a platform) without a subscription.

Pick a server, tap **Start**, switch to your game. That's it.

## Features

- **SRT and RTMP/RTMPS** output (SRT caller mode with `streamid`, `passphrase`, `latency` and other options in the URL)
- **Whole-screen capture** through Apple's ReplayKit broadcast extension, so it keeps streaming while you're in another app
- **Game audio and mic**, each with its own on/off switch and volume
- **Saved server presets**, so you can switch between home OBS, a cloud relay and Twitch quickly
- **H.264 or HEVC (H.265)**, 720p/1080p/native, 30/60 fps, 1.5–15 Mbps
- **Recovers from bad connections:**
  - retries forever with back-off while the broadcast is running (instead of giving up after 3 tries)
  - reconnects straight away when you move between Wi-Fi and cellular
  - waits for the network to come back instead of burning retries in a dead zone
  - spots a stuck connection (data queued, nothing leaving) and restarts it
  - adaptive bitrate lowers quality under congestion instead of freezing
  - drops frames while offline rather than buffering them, so the extension stays under iOS's ~50 MB memory limit
- Live status in the app (state, upload kbps, reconnect count, uptime) and a **Stop** button
- No accounts, no ads, no tracking

## Setup (build it yourself)

You need a Mac with **Xcode 26 or later** (the streaming library needs the iOS 26 SDK). A free Apple ID is enough to put it on your own phone.

1. Install XcodeGen (it generates the Xcode project from `project.yml`):
   ```sh
   brew install xcodegen
   ```
2. Clone and configure your bundle ID. Bundle IDs must be unique to your Apple account:
   ```sh
   git clone https://github.com/missingo2141/screenrelay.git
   cd screenrelay
   echo 'BUNDLE_ID_PREFIX = com.yourname' > Config/Local.xcconfig
   ```
   Optionally add `DEVELOPMENT_TEAM = XXXXXXXXXX` to the same file (your Team ID from Xcode → Settings → Accounts).
3. Generate and open the project:
   ```sh
   xcodegen generate
   open ScreenRelay.xcodeproj
   ```
4. For **both** targets (`ScreenRelay` and `ScreenRelayBroadcast`), open *Signing & Capabilities* and pick your team. Xcode registers the App Group (`group.<prefix>.screenrelay`) automatically.
5. Plug in your iPhone, select it as the run destination and press **Run**. The first build downloads HaishinKit and its dependencies, which takes a few minutes.
6. On the phone, trust the developer profile: *Settings → General → VPN & Device Management*.

### Free Apple ID limits

- Apps signed with a free account **expire after 7 days**. Just hit Run in Xcode again to refresh.
- A free account can have only a few sideloaded apps installed at once.
- To publish on the App Store or TestFlight you need the paid Apple Developer Program.

### Troubleshooting

- **"Personal development teams do not support the App Groups capability"**: Apple's rules for free accounts change from time to time. If you hit this, the app still builds once you remove the App Group from both targets, but settings won't reach the extension. The proper fix is a paid account.
- **Broadcast ends right away with "No server set up yet"**: add a server in the app first, and make sure both targets use the same App Group.
- **Black or frozen video in OBS**: check that the Media Source's input format is `mpegts`, and try `latency=2000` on both ends.

## Using it

1. Open ScreenRelay → **Add your first server**.
2. Paste your address. You can paste the full address with the key already in it, or the server address with the key in the **Stream key / Stream ID** box. ScreenRelay merges them and shows the final address before you save. Use the eye button to reveal the hidden parts.
   | Where | URL |
   |---|---|
   | OBS on your PC (Media Source set to listen) | `srt://<pc-ip>:9000?latency=2000` |
   | MediaMTX / SRS | `srt://host:8890?streamid=publish:live` |
   | BELABOX Cloud / SRT relay | `srt://host:port` + Stream ID |
   | Twitch | `rtmp://live.twitch.tv/app` + stream key |
3. Tap **Start broadcast** → **Start Broadcast**. Turn on *Microphone* in that sheet if you want your voice.
4. Switch to your game.

**OBS receiver:** add a *Media Source*, untick *Local File*, set Input to `srt://0.0.0.0:9000?mode=listener` and Input Format to `mpegts`.

### Tips

- **SRT latency**: `latency=2000` (2 s) rides out mobile-network hiccups well. Go lower on solid Wi-Fi.
- **Bitrate**: 4–6 Mbps at 1080p30 is plenty for a game screen. Use HEVC to get more out of a weak connection.
- **Keyframe every 1 s** helps the picture recover faster after packet loss.
- iOS stops sending frames when nothing on screen changes. That's normal, and video resumes as soon as the screen moves.

## Something not working?

Open **Diagnostics log** in the app. The broadcast extension has no screen of its own, so it writes what it's doing there: when it started, the address it connected to (keys hidden), errors and reconnects. **Copy** puts the whole log on the clipboard so you can paste it into an issue.

## Project layout

```
App/                 SwiftUI app: presets, settings, status, start/stop
BroadcastExtension/  ReplayKit upload extension
  SampleHandler.swift     receives screen/audio buffers from iOS
  StreamController.swift  encoder + session lifecycle, reconnect logic
  TrafficMonitor.swift    adaptive bitrate + stall detection
Shared/              Settings and status models shared through the App Group
project.yml          XcodeGen project definition
```

The app and the extension can't talk directly. The app writes settings to the shared App Group, the extension writes its status back, and the Stop button sends a Darwin notification.

## Roadmap ideas

- SRTLA (bonding several connections, like BELABOX)
- Landscape rotation handling
- QR code import of server URLs
- Local recording alongside the stream

## License

MIT. See [LICENSE](LICENSE).

Streaming is powered by [HaishinKit](https://github.com/HaishinKit/HaishinKit.swift) (BSD-3-Clause), which uses [libsrt](https://github.com/Haivision/srt) (MPL-2.0). See [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md).
