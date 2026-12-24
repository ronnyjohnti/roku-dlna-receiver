# Roku DLNA Receiver

Standalone **UPnP / DLNA MediaRenderer (DMR)** built natively in **BrightScript + SceneGraph** for Roku OS devices — no companion PC, server, or bridge required.

While the app is open on screen, your Roku TV announces itself on the local network via SSDP so DLNA-compatible media apps (such as Web Video Caster, BubbleUPnP, Kodi, or any custom UPnP control point) can cast non-DRM HTTP/HTTPS video streams directly to the native Roku `<Video>` player.

> **Important limitation:** Roku OS does not allow third-party apps to run background services. The TV is discoverable as a DLNA renderer only while this app is open in the foreground.

## Features

- **Native SSDP discovery** (`roDataGramSocket` on UDP `1900`, multicast `239.255.255.250`) responding to `M-SEARCH` and sending periodic `ssdp:alive` / `ssdp:byebye` announcements.
- **Embedded HTTP/SOAP server** (`roStreamSocket` on TCP `8200`) implementing:
  - `AVTransport:1` (`SetAVTransportURI`, `Play`, `Pause`, `Stop`, `Seek`, `GetTransportInfo`, `GetPositionInfo`, `GetMediaInfo`)
  - `RenderingControl:1` (`GetVolume`, `SetVolume`, `GetMute`, `SetMute`)
  - `ConnectionManager:1` (`GetProtocolInfo`, `GetCurrentConnectionIDs`, `GetCurrentConnectionInfo`)
  - Minimal event subscription stub (`SUBSCRIBE` / `UNSUBSCRIBE` on `/event/*`)
  - Status endpoint (`GET /status`)
- **Subtitle extraction** from DIDL-Lite metadata when direct `.srt` / `.vtt` URLs are provided.
- **Automatic format detection** (`hls`, `dash`, `mp4`, `mkv`, `ism`).
- **Built-in Web Remote UI** served directly by the Roku at `http://<ROKU_IP>:8200/` (same-origin HTTP — zero CORS or Mixed Content issues on laptop, Android, and iOS).
- **JSON HTTP API** (`POST /api/play`, `POST /api/control`) supporting custom `Referer` / `User-Agent` headers via Roku `ContentNode.HttpHeaders`.
- **Companion Browser Extension** (`extension/`, Manifest V3) for Chrome/Edge/Brave/Firefox (desktop & Firefox Android) that detects `.m3u8`/`.mp4`/`.mpd` streams (including inside `<iframe>`) and casts them with captured headers.
- **ECP / deep link input support** (`supports_input_launch=1` + `roInput`) so an external bridge can also launch or push media via `POST /launch/<app_id>?url=...` or `POST /input?url=...`.
- **Clean shutdown** sending `ssdp:byebye` and closing all sockets when exiting via the `Back` key.
- **Zero external dependencies** (packaging script uses Python standard library only).

## Compatibility & Limitations

- **DRM-protected services are not supported:** official streaming apps (Netflix, Prime Video, Disney+, etc.) do not expose DLNA casting due to DRM restrictions.
- **Supported codecs:** limited to what the Roku hardware decoder supports natively (typically H.264/HEVC, AAC, MP4, HLS `.m3u8`, DASH `.mpd`).
- **Protected streams:** if a media source requires custom `Referer` / `User-Agent` headers or IP binding, enable routing/proxying on the casting app (e.g., *"Route video through phone"* in Web Video Caster) or place an HTTP proxy on your LAN.
- **Local network only:** designed exclusively for trusted home LANs; do not expose port `8200` to the internet.

## Project Structure

```text
roku-dlna-receiver/
├── roku-app/
│   ├── manifest
│   ├── source/
│   │   └── main.brs              # Entry point (screen lifecycle + roInput)
│   ├── components/
│   │   ├── MainScene.xml         # Fullscreen Video + waiting/error overlay
│   │   ├── MainScene.brs         # Playback state machine & remote controls
│   │   ├── DlnaServerTask.xml    # Background Task interface
│   │   ├── DlnaServerTask.brs    # SSDP multicast + HTTP/SOAP/JSON server loop
│   │   ├── DlnaWebUi.brs         # Embedded HTTP remote control web UI
│   │   └── DlnaXml.brs           # UPnP XML/SCPD builders & SOAP helpers
│   └── images/                   # Focus icons & splash screens (HD/SD)
├── extension/                    # Manifest V3 browser extension (Chrome/Firefox/Orion)
│   ├── manifest.json
│   ├── background.js             # webRequest stream sniffer + Roku API sender
│   ├── content.js                # DOM <video> detector + floating Cast button
│   ├── page_hook.js              # Passive fetch/XHR stream observer (iOS fallback)
│   ├── popup.html / .css / .js   # Compact stream list, settings & remote controls
│   └── icons/                    # Extension icons (16/48/128)
├── scripts/
│   ├── package-roku.py           # Generates artwork & builds Roku dist zip
│   └── package-extension.py      # Builds Chrome & Firefox extension zips
├── LICENSE
└── README.md
```

## Quick Start (Developer Mode / Sideload)

### 1. Enable Developer Mode on Roku

On your Roku remote, press:
`Home ×3, Up ×2, Right, Left, Right, Left, Right`

Follow the on-screen instructions to set a developer password and note the TV's local IP address (e.g., `192.168.1.50`).

### 2. Package the app

```bash
python3 scripts/package-roku.py
```

This creates `dist/roku-dlna-receiver.zip`. (To regenerate the PNG artwork from scratch, pass `--force-assets`.)

### 3. Sideload onto the TV

**Via browser:** open `http://<ROKU_IP>`, sign in as `rokudev` with your developer password, upload `dist/roku-dlna-receiver.zip`, and click **Install**.

**Via `curl`:**

```bash
curl --digest -u rokudev:<DEV_PASSWORD> \
  -F "mysubmit=Replace" \
  -F "archive=@dist/roku-dlna-receiver.zip" \
  http://<ROKU_IP>/plugin_install
```

Once installed, the app opens automatically showing:
`Pronto! Visível como "Roku TV (DLNA)" (<ROKU_IP>:8200)`

## Publishing as a Roku Beta Channel

A **Beta Channel** lets you install the app permanently on your Roku (or share it via an invite code) without occupying the single Developer Mode sideload slot and without going through public Store certification.

### 1. Generate a signing key on your Roku

1. Connect via telnet to the Roku developer console (port `8080`):
   ```bash
   telnet <ROKU_IP> 8080
   ```
2. Run:
   ```text
   genkey
   ```
3. Save the displayed **password** and **Dev ID** securely. Never commit signing keys or passwords to Git.

### 2. Create the signed `.pkg`

1. With the app already sideloaded on the TV, open `http://<ROKU_IP>/plugin_package` (log in as `rokudev`).
2. Enter your **App Name**, **Version**, and the `genkey` password.
3. Click **Package** and download the generated `.pkg` file.

### 3. Upload to the Roku Developer Dashboard

1. Sign in at [developer.roku.com](https://developer.roku.com/) and open **Manage My Channels**.
2. Create a new **Beta Channel** (Public Store certification is **not** required for Beta Channels).
3. Complete the channel metadata and upload your signed `.pkg` file.
4. Copy the generated **access code** and add the channel to your Roku account at `https://my.roku.com/add/<ACCESS_CODE>`.
5. On the TV, go to **Settings → System → System update → Check now** to install it.

> **Note:** Beta Channels are intended for private testing and personal use. If you ever submit to the public Roku Streaming Store, additional certification requirements apply (e.g., store artwork/metadata, privacy policy URL, `roAppMemoryMonitor` compliance, and deep-linking review if `supports_input_launch=1` is enabled).

## Remote Controls

| Key | Action |
| --- | --- |
| `OK` / `Play` | Pause or resume playback |
| `Left` / `Right` | Seek backward / forward 10 seconds |
| `Back` | Stop playback and return to waiting screen (press again to exit) |

## Endpoints

| Endpoint | Method | Purpose |
| --- | --- | --- |
| `/` or `/web` | `GET` | Built-in mobile-friendly web remote control |
| `/api/play` | `POST` | JSON API to play a stream with optional `referer`, `userAgent`, `headers`, `subtitle`, `title`, `format` |
| `/api/control` | `POST` | JSON API for `pause`, `resume`, `stop`, `seek` (`targetSec`) |
| `/description.xml` | `GET` | UPnP `MediaRenderer:1` device description |
| `/scpd/avtransport.xml` | `GET` | `AVTransport:1` SCPD |
| `/scpd/renderingcontrol.xml` | `GET` | `RenderingControl:1` SCPD |
| `/scpd/connectionmanager.xml` | `GET` | `ConnectionManager:1` SCPD |
| `/control/avtransport` | `POST` | SOAP transport actions |
| `/control/renderingcontrol` | `POST` | SOAP volume/mute actions |
| `/control/connectionmanager` | `POST` | SOAP protocol/connection info |
| `/event/*` | `SUBSCRIBE` / `UNSUBSCRIBE` | Event subscription stub |
| `/status` | `GET` | Current playback state as JSON (with CORS headers) |

### JSON API Examples

```bash
# Play with optional headers (Referer / User-Agent)
curl -X POST "http://<ROKU_IP>:8200/api/play" \
  -H "Content-Type: application/json" \
  -d '{"url":"https://example.com/stream.m3u8","title":"Demo","referer":"https://example.com/"}'

# Playback control
curl -X POST "http://<ROKU_IP>:8200/api/control" \
  -H "Content-Type: application/json" \
  -d '{"action":"pause"}'
```

## Browser Extension (Laptop / Firefox Android / Orion iOS)

The `extension/` folder contains a zero-dependency **Manifest V3** extension (`v1.1.0`) that detects `.m3u8`, `.mp4`, `.mpd`, `.mkv`, and `.webm` streams (including inside `<iframe>`) through three complementary layers:

1. **`webRequest`** header/MIME inspection (desktop Chrome/Edge/Brave/Firefox).
2. **DOM `<video>` / `<source>` scanning** (`all_frames: true`).
3. **Passive `fetch` / `XMLHttpRequest` observer** (`page_hook.js`) — catches streams on WebKit/mobile browsers such as **Orion iOS** where `webRequest` may not fire for native video requests.

It also displays a **floating Cast button** in the top-right corner of `<video>` elements whenever the video is **not** in fullscreen (toggleable in the extension settings). All requests are sent from the background script directly to `POST http://<ROKU_IP>:8200/api/play`, avoiding page CORS and Mixed Content blocks.

### Build packages

```bash
python3 scripts/package-extension.py
```

This creates:
- `dist/roku-dlna-extension-chrome.zip` (Chrome, Edge, Brave, Kiwi, Orion)
- `dist/roku-dlna-extension-firefox.zip` (Firefox Desktop, Firefox Android — also recommended to try on Orion iOS if `service_worker` behaves inconsistently)

### Load unpacked in Chrome / Edge / Brave

1. Open `chrome://extensions` and enable **Developer mode**.
2. Click **Load unpacked** and select the `extension/` folder.
3. Click the extension icon, enter your Roku IP (e.g. `192.168.1.50`), and save.
4. Open a video page, start playback so the stream request fires, open the popup, and click **Transmitir**.

### Load on Firefox (Desktop / Android)

- **Desktop:** open `about:debugging#/runtime/this-firefox` → **Load Temporary Add-on** → select `dist/roku-dlna-extension-firefox.zip`.
- **Android:** use Firefox Nightly/Fennec or another WebExtension-capable mobile browser to install `dist/roku-dlna-extension-firefox.zip`.

> **iOS note:** Official Chrome/Safari on iOS do not support arbitrary unpacked WebExtensions. Use the built-in web UI at `http://<ROKU_IP>:8200/` (add it to your Home Screen), an **Apple Shortcut** posting to `/api/play`, or a browser with extension support (such as Orion).

## ECP / External Bridge Integration

Because `supports_input_launch=1` is enabled, you can also push a stream directly over Roku's local External Control Protocol (port `8060`):

```bash
# Cold launch (replace `dev` with the channel ID if installed as a Beta Channel)
curl -X POST "http://<ROKU_IP>:8060/launch/dev?url=https%3A%2F%2Fexample.com%2Fvideo.mp4&format=mp4&title=Demo"

# Send new video while the app is already open
curl -X POST "http://<ROKU_IP>:8060/input?url=https%3A%2F%2Fexample.com%2Fvideo.mp4&format=mp4"
```

Supported query parameters: `url` (required), `format` (`hls`, `mp4`, `mkv`, `dash`, `ism`), `title`, `subtitle`.

## Troubleshooting

- **TV does not appear in casting app:**
  - Confirm the Roku TV and casting device are on the same LAN/subnet and that router **AP/Client Isolation** is disabled.
  - Check the BrightScript debug console on port `8085`: you should see:
    `[DLNA-STANDALONE] udpBindOk=true joinedMcast=true status= 0`
  - Verify `http://<ROKU_IP>:8200/description.xml` opens from another device on the same network.
- **Video loads then fails immediately:**
  - Check the error code displayed on the TV screen or via port `8085`.
  - Confirm the stream URL uses a Roku-compatible codec/container and does not require hidden browser cookies or custom headers.
- **Debug logs:**
  ```bash
  nc <ROKU_IP> 8085
  ```
  (Or any telnet client on port `8085`.)

## Implementation Notes

- BrightScript's `roDataGramSocket.JoinGroup()` requires an `roSocketAddress` object (not a plain IP string).
- All sockets run inside a SceneGraph `<Task>` node as required by Roku OS.
- Local variables avoid colliding with BrightScript builtin function names (e.g., `curPos` instead of `pos`).
- HTTP bodies over `256 KiB` are rejected with `413 Payload Too Large` to keep memory usage bounded.

## License

[MIT](LICENSE)
