# Petbitty

**Tiny characters for your desktop.**

A free, native macOS menu bar companion written in Swift, SwiftUI and AppKit. Choose from 53 characters, including Dewdrop the jumping dolphin, a little sailing ship, capybara, seedling spirit, cream pudding slime and soft-spined hedgehog and let them walk or crawl along the bottom edge of your screen, rest in place, or share an occasional photo or system balloon.

## Status

The public repository contains the Swift source and core checks. The local 0.8.0 preview also has 53 character packs. A public installer and Homebrew tap are pending a distributable character set.

To check the public source on macOS with Xcode or Command Line Tools, run `bash scripts/test-core.sh`. The app build and the artwork-dependent tests below require a complete local `Resources/Characters/` directory. See [releasing](docs/RELEASING.md) for release requirements.

## Try the local app

Requires macOS 14 or later and Apple's free Command Line Tools or Xcode. No Node.js, paid developer account, server or API key is required.

```bash
xcode-select --install # Only if Apple's developer tools are not installed
bash scripts/test-core.sh
bash scripts/build-app.sh
open dist/Petbitty.app
```

Builds the architecture of your Mac (Apple silicon or Intel). The menu bar paw icon opens controls and Settings. Closing Settings leaves the companion running. Use **Quit Petbitty** in the menu bar to quit.

Quit the running app before rebuilding. The build script refuses to overwrite an active app's executable or signature.

## Install a published release (planned)

The simplest installation is to download `Petbitty.dmg` from this repository's Releases page, open it, and drag `Petbitty.app` to Applications. Then open Petbitty from Applications or Spotlight.

Petbitty uses a local ad-hoc signature and is **not notarized by Apple**. macOS may block its first launch. If you trust the download, try opening it, then go to **System Settings → Privacy & Security → Open Anyway** if that option is offered. macOS behavior varies by version and policy. Do not disable Gatekeeper or System Integrity Protection.

### Homebrew (after the tap is published)

The publisher will maintain a free custom tap. Replace `OWNER` with the actual publishing account; these commands are examples, not a currently available installation:

```bash
brew tap OWNER/petbitty
brew install --cask petbitty
```

To update through Homebrew:

```bash
brew update
brew upgrade --cask petbitty
```

Homebrew does not remove macOS's security checks. This app is not submitted to the official Homebrew Cask repository. `npx` and Node.js are not needed.

## Capture and display tools (0.7.0)

- **Display → Soft Corners:** enable black, click-through masks in all four physical screen corners. Adjust the linked radius or each corner separately (0–200 points); choose the companion display or all displays.
- **Display → Walking Area:** choose Full Width or Custom Range. Drag the two preview markers or adjust Start/End; optional screen guides appear while Display settings are open. Bounds follow the idle silhouette and selected screen. A range narrower than the character holds it still at its centre.
- **Command + Shift + 2:** immediately enter Area screenshot selection with a paw crosshair. Drag/release to capture. A compact **Area / Screen / Video / X** toolbar can be moved by its grip or blank margins; it remembers its position for this session. Screen captures the clicked display; Video toggles recording independently from Area/Screen. Escape/X cancels. If another app owns the hotkey, use **Capture…** in the menu bar or **Open Capture** in Display.
- **Review:** Select moves an object, corner handles resize it and a callout's target handle moves its pointer independently. Text/Pen/Rectangle/Arrow/Callout tools draw on the image; they never drag the window. Only the header grip moves the editor window. Select an object to edit its text, font, stroke/fill/text colors and line width; callouts offer Speech/Straight/Elbow pointers with None/Dot/Arrow ends. Undo/Redo restores document changes.
- **Canvas:** Add space or adjust per-side padding to place text and shapes outside the original screenshot. Background presets are Transparent/White/Cream/Black plus a custom color. The checkerboard and original-photo edge guide are editor-only. Copy/Save/OCR/Pin use the full expanded composition; transparent PNG preserves alpha. The original screenshot pixels remain unchanged.
- **Output:** Copy exports the annotated image to the clipboard without creating a screenshot file. Save opens a destination picker (PNG images/MOV video); replacing an existing file requires the native save dialog confirmation.
- **OCR:** recognizes screenshot text locally using Vision and lets you copy the result. English and Thai are selected where supported by the installed macOS recognizer; text quality and supported languages vary.
- **Pin to Dashboard:** retains an image or video in the **Captures** tab of the Option+Command Dashboard for this app session. Copy, preview, unpin or remove it there. Session pins do not survive quitting: Save explicitly if you want a permanent file.
- **Video:** silent screen-only recording, up to five minutes and a 3840-pixel longest edge. The toolbar disappears when recording starts. Stop with the red menu-bar Stop/timer control or **Stop Screen Recording** in the Petbitty menu; no floating Stop window is shown. A private temporary MOV is required during recording; discard/quit removes Petbitty's temporary copy. Copying a video references that temporary file, so save it before quitting if another app needs later access. No microphone or system audio is recorded.

Screenshots stay in memory until Save (at most 10 captures, 160MB retained decoded images; individual images up to40MP). Screen Recording permission is requested by macOS when you initiate capture; nothing is captured on launch. One selection belongs to one display. Petbitty's own windows, companions and corner masks are excluded from captures. Its status item is hidden during still selection/capture, and an external app's menu is restored before capture when needed. Videos omit the macOS menu bar so the recording controls cannot enter the result. If the active Petbitty menu cannot be restored to another app, still capture also omits the menu bar; the status explains this fallback. Live permission prompts, physical display arrangements and recorded playback need checking on your Mac; automated checks use synthetic images and never capture your desktop.

System Info timing fields now preserve partially typed numbers and the caret while animation refreshes. Press Enter or leave the field to commit; invalid input restores the previous value, and valid values use the displayed bounds.

## Using Petbitty

- **Characters:** search and choose among 53 bundled characters, or import a character folder. The new collection adds 41 cartoon cats and dogs. The 41 cartoon packs have four or five walking poses, a distance-based walking cadence, and drawn transitions for sitting, falling asleep, waking and edge turns. Corgi also has animated idle, sleep and play clips.
- **Display:** adjust size, opacity, screen, click-through and vertical position. Choose **Screen bottom** or **Above the Dock** as the bottom reference. Move the slider, enter a signed **Vertical offset** in points, or use **Lower / Higher** for one-point steps. Negative values move down; positive values move up. **Align to Screen Bottom** sets the visible idle ground to the physical bottom, compensating for transparent sprite padding even after resizing. Positions are saved separately for each bundled or imported character. Walking stays horizontal at the selected height. Extreme offsets are constrained to keep part of the character reachable after a display change. Screen-bottom mode may overlap the Dock; choose Above the Dock to leave space for it.
- **Movement:** walk along the bottom edge with eased starts, stops and turns. Actions finish a cycle before settling, sleeping or waking; play and stretch finish once. Each action has its own timing and holds. Stay in place keeps idle animation; Pause preserves the exact pose, including transitions. System Reduce Motion is respected. Pebble crawls at 28% of the selected walking speed.
- **Balloons:** import local photos, add a message, choose the interval in minutes or hours and how long each balloon appears. One balloon appears at a time.
- **System Info:** choose from eleven categories: battery/charging, CPU usage, estimated RAM usage with used/total GiB, free disk space, swap usage, network download/upload, awake time, thermal pressure, power source/Low Power Mode, CPU load average, and battery temperature on supported Macs. Each category has its own switch; new optional categories start off so existing selections stay intact. Set **Show every** in seconds, minutes or hours (1 second–24 hours), and **Hide after** in seconds (1–60). The same controls are available under **Balloons → System balloon timing**. Selected readings rotate, one per balloon; a round is skipped if another balloon is still visible. Changes apply to the next scheduled balloon and survive restarting. Unsupported readings are skipped.
- **Schedule:** hide for any number of minutes or hours and return to the previous mode automatically, including after restarting the app. Quiet hours silence scheduled balloons.
- **Updates & About:** configure the publisher's `owner/repository` to check GitHub Releases and open an available update's download page. Automatic replacement/relaunch is not implemented yet.

Readings refresh every five seconds. Network throughput averages physical `en*` Ethernet/Wi-Fi interface byte counters between samples and is shown in decimal KB/s or MB/s; VPN, loopback and AWDL traffic are not counted separately. The first sample waits for a baseline. RAM/swap use binary GiB; memory remains an estimate, not Activity Monitor's memory-pressure score. Awake time excludes sleep. CPU load averages cover 1/5/15 minutes and are task counts, not percentages. Thermal pressure is macOS's Nominal/Fair/Serious/Critical state, **not a sensor temperature in °C**. These readings use local native APIs without an administrator helper or additional service.

Click-through is on by default. With it off, single-click previews a system balloon; double-click opens Settings. You can always use the menu bar.

Display drawing follows the screen clock up to 60 Hz; source poses keep their own frame durations. Balloons keep a steady body and extend their tail to the changing pose. They switch below the character with an upward tail near the screen top. Artwork and bounds are prepared before playback to avoid a first-transition loading pause.

## Dashboard Balloon

Hold **Option + Command** (two seconds by default) to open your companion's pinned dashboard, or choose **Open Dashboard** from the menu bar. Release the keys before invoking it again. The character stops immediately and the dashboard stays open until **×**. Its scalloped cream/peach shell, layered biscuit edge, pawprint details and horizontal native pill tabs follow the approved image concept, with one attached tail. Scroll to see every selected measurement. Ordinary automatic Balloons wait while it is open.

- **Measurements:** show the readings enabled in System Info. CPU, memory and battery include up to one minute of real samples. Battery also shows estimated time remaining or until full when macOS provides it.
- **Files:** the same reference-only shelf, with cumulative drops and native individual/batch exports.
- **Media:** connected player/title/artist, real embedded Music artwork or the exact Spotify artwork URL, paused state and explicit previous/play/pause/next controls. Missing artwork is labelled unavailable.
- **App Volume:** explicitly start the system audio mixer to find audio-producing applications, including browsers. Each available app has a gain slider up to 200%, mute/unmute, level reset, and an output picker. With System Default selected and gain at 100%, apps use native playback. Selecting a different device or changing gain opens a process tap. If a selected output disconnects, the route is released and native playback resumes. Boost can clip loud peaks. This uses public Core Audio process taps and the chosen output device. macOS may request system audio permission. Stop mixer restores ordinary output; the app never saves or uploads audio.

Change the modifier chord in **Display → Dashboard Balloon** (Option+Command, Control+Option or Control+Command); set the hold duration from 0.5 to 5 seconds and choose the Dashboard color in the same section. No keystrokes are recorded or Accessibility permission requested for the modifier-state check. Hidden/Meeting/Presentation modes temporarily hide the dashboard with the character; it returns when the character does, unless explicitly closed. Position/size/display changes deliberately reposition it; sprite breathing/pose changes do not move the window.

Native tabs now use full-bounds button targets and a key-eligible panel; automated checks send real down/up events repeatedly. Universal app audio routing requires macOS14.2+ and system audio permission, without a driver or paid dependency. Protected/exclusive audio, unusual devices/layouts or clients macOS does not expose may be unavailable; those sliders are disabled with an error. The first engine supports native Float32 PCM, stereo mixdown into mono/stereo default output; extra surround channels are silent. Browser/helper attribution is best effort. Live permission, physical audio playback and real player cover availability still require user-side validation; automated tests never capture user audio.

## Image & Link Tools and Favorite Folders

Open the Option+Command Dashboard, then choose **Image & Link Tools**. Configure the action before dropping up to30 local images onto its drop area. Processing runs in the background and creates sibling files beside each original:

| Action | Options | New filename |
|---|---|---|
| Resize | Width OR height in pixels; aspect ratio preserved | `name_Resize.ext` |
| Compress | Output format and JPEG/HEIC quality | `name_compressed.ext` |
| Convert | JPEG, PNG, HEIC, TIFF or BMP, according to native encoder availability | Original basename with new extension |
| Metadata | Remove descriptive/location metadata, or edit title, description, artist and copyright | `name_metadata.ext` |

Existing paths are never overwritten: numbered suffixes resolve collisions, including same-format conversion. Compression succeeds only if the result is actually smaller. Images are limited to50MB/40MP; animated and multipage inputs are explicitly refused. Alpha becomes white when converting to JPEG. Resize/convert/compress produce normalized8-bit RGB output; metadata uses ImageIO's lossless source-copy path, preserving encoded pixels and render orientation. If a format cannot be edited losslessly, the app asks you to convert a copy first. Metadata tools cover standard descriptive/GPS fields; arbitrary proprietary tags are not an editable metadata inspector.

Paste or drop a web URL in **Shorten a link**, then press the explicit button. Only that link is sent to the free no-key [is.gd API](https://is.gd/apishorteningreference.php); third-party availability/rate limits apply. No image upload or app backend is used. Tests used only a public example.com URL.

**Favorite Folders** stores up to five directory bookmarks. Add a folder, click its shortcut, and choose List or Thumbnails; click a file to open it or a folder to browse deeper. Root/Refresh and Finder access are available. Image thumbnails are generated locally; unsupported file types show document icons. List and thumbnail views sort by Date Modified, newest first. The browser scans in the background while retaining only the newest500 entries, with a visible limit notice; superseded work is cancelled. Removing a favorite deletes only its bookmark. Configurations and favorites persist on this Mac.

The character's carry Balloon uses the same cream/peach scalloped design. The Media card is centered. All tools/folder browsing live in the Dashboard; App Volume continues to be opt-in.

## Daily companion tools

- **File Shelf:** drag files onto the character repeatedly to collect up to 100 file/folder references from different places. The companion grows slightly and shows a count. Hover to see names; drag the character or Drag all to export the batch, or drag an individual filename. Accepted native transfers remove exported references; cancellation preserves them. Removing references leaves original files untouched.
- **Daily Tools:** Focus/rest timers, reminders, tasks, wellness prompts, notes/vocabulary, world clocks, mood history and summaries. Show all exposes older records for management.
- **Automations:** context modes, conditional rules, source priorities, local JSON message extensions, quick actions and Apple Shortcuts. Routine balloons default to Unlimited to preserve configured intervals; an optional hourly cap is available. Important reminders bypass that cap while respecting quiet/hidden modes.
- **Weather and Connections:** optional cached weather, explicit city/location selection, read-only upcoming Calendar events, Music/Spotify track notices with the player name and conservative selected-folder download completion notices. Services begin off.

Weather uses the free [MET Norway service](https://docs.api.met.no/doc/FAQ.html), with attribution, caching and a real contact identifier supplied by the user. No paid API key is required. Media supports running Apple Music and Spotify apps, each enabled separately; the player name appears beside the title and artist. Browser players are not supported. Download notices do not measure percentage or prove completion for every downloader. Live private-service permissions were not exercised during automated verification.

The Balloon body and pointer share one continuous shape/material. Queued messages respect Focus, quiet hours, manual interactions and source switches. Read the [daily companion guide](docs/companion-tools.md) for exact behavior and limitations.

## Character packs

Use **Import Character…** and choose a folder containing `manifest.json` and its sprite sheet:

```json
{
  "id": "my-companion",
  "name": "My Companion",
  "image": "sprites.png",
  "columns": 8,
  "rows": 8,
  "fps": 8,
  "actions": {
    "walk": 0,
    "idle": 1,
    "sleep": 2,
    "eat": 3,
    "groom": 4,
    "play": 5,
    "stretch": 6
  }
}
```

Rows and columns start at zero in `actions`. Images use equally spaced cells read left to right, top to bottom. Keep a consistent ground anchor and character scale. `walk` and `idle` are required; missing optional actions fall back to idle. Use a unique ASCII ID, a plain relative image filename, 1–32 rows/columns, and 1–30 FPS. Maximum image size: 25 MB, 8192 px per edge, 24 megapixels. Right-click an imported character in Settings to remove it; bundled characters remain available.

Existing packs retain their FPS setting. Optional `clips`, `transitions`, `transitionImage` and `speedMultiplier` add custom animation timing and transition artwork; see [animation pack format](docs/animation-packs.md).

Mochi's final waving row was removed from the artwork. Its source canvas still has eight row slots; the manifest maps only the seven retained actions. No character in this preview uses a waving action.

## Local data and privacy

Photos, imported characters and preferences are stored in:

```text
~/Library/Application Support/Petbitty/
```

Personal content stays on this Mac. Optional system audio processing stays in memory; nothing is recorded to disk or uploaded. Connected Spotify artwork is fetched from the exact player-supplied HTTPS URL using a bounded ephemeral cache. Optional weather sends selected coordinates and the configured contact identifier to MET Norway; explicit city lookup uses Apple geocoding. Location is requested only through its button. Calendar and Music access require explicit permission. GitHub update checks use the configured public repository. No analytics, login, subscriptions or cloud backend. Local resource readings refresh every five seconds. See the [daily companion guide](docs/companion-tools.md) for permissions, caching and adapter limits.

## Known limits of this preview

- Generated sprite sheets are concept artwork. Some frames vary in anatomy, alignment and edge quality; they need an art cleanup pass before a stable release.
- Optional battery temperature reads the physical smart-battery sensor where exposed. CPU temperature is unavailable. Thermal pressure remains a separate reading.
- Only bottom-edge movement is implemented. Left/right/top paths are future work.
- The pet floats above ordinary app windows. Full-screen/Spaces behavior depends on macOS; automatic full-screen hiding is future work.
- Sound, launch at login, Wi-Fi information and automatic update installation are future work.

## Build a disk image

```bash
bash scripts/build-app.sh
bash scripts/package-dmg.sh
```

The output is `dist/Petbitty.app` and `dist/Petbitty.dmg`. The local app is staged in `~/Library/Caches/org.petbitty.build/` with a link in `dist`, avoiding iCloud file-provider metadata that can invalidate executable signatures in Documents. The DMG contains the complete app and can be moved independently. Ad-hoc signing is free and is not Apple Developer ID signing or notarization.

## Tests

```bash
bash scripts/test-core.sh
bash scripts/test-animation.sh
bash scripts/test-clips.sh
bash scripts/test-actions.sh
bash scripts/test-audio-mixer.sh
bash scripts/test-media-artwork.sh
bash scripts/test-image-tools.sh
bash scripts/test-dashboard.sh
bash scripts/test-tools.sh
bash scripts/test-shelf.sh
bash scripts/test-companion-store.sh
bash scripts/test-app.sh
bash scripts/test-runtime.sh
bash scripts/test-settings.sh
bash scripts/test-settings.sh --gallery
bash scripts/test-settings.sh --position
bash scripts/test-settings.sh --metrics
bash scripts/test-settings.sh --daily
bash scripts/test-settings.sh --shelf
bash scripts/test-settings.sh --automation
bash scripts/test-settings.sh --weather
bash scripts/test-settings.sh --connections
bash scripts/test-settings.sh --lists
bash scripts/render-animation-preview.sh
```

The portable Swift checks run without XCTest. Full Xcode installations can also run `swift test`. Some mixed-version Command Line Tools installations include an old private PackageDescription interface. For that specific linker error, use `SWIFT_EXEC="$PWD/scripts/swift-local" swift build`. The workaround mirrors interfaces inside this project; it never changes Apple's installed toolchain. Local app builds do not depend on SwiftPM.

Runtime regression checks use isolated local data and the real AppKit event loop. They verify scheduled system and photo balloons without clicking Preview, automatic expiry and recurrence, hiding/returning, and visible-art anchors at 70px and 260px. Intervals are accelerated only inside the test process. Failed checks exit normally with a message instead of triggering a macOS crash/restart dialog.

Settings checks host the production SwiftUI view in a separate process, starting on System Info. They exercise its native text fields and unit menu, verify seconds/minutes/hours conversions, bounds and saved values, and render `.build/regressions/system-timing.png`. No input events or accessibility commands are sent to the user's running app, and its saved preferences are not changed.

The position fixture starts on Display and verifies signed native input, reference selection, per-character restoration and persistence. Runtime checks move the actual pet and balloon panels together and check bottom alignment at both 70pt and 260pt for all twelve characters. Display-origin and reachability limits also have synthetic multi-display geometry coverage; physical multi-display switching has not been exercised.

The metrics fixture exercises all six additional native switches and verifies saved selections. App checks cover the real sensor reads, unavailable/disabled reading suppression, units and throughput calculations, including newly connected interfaces and reset counters.

## License and artwork

Source code and documentation use the [MIT license](LICENSE). Character images are excluded from that grant: the current artwork was generated from the supplied visual reference. Confirm character distribution rights before public publication; the code license does not grant rights to the reference artwork.

## Chubby Beetle and full Dashboard interaction (0.6.1)

Chubby Beetle is a smug white cat driving a cream/apricot vintage car. Seven mapped clips provide driving, parked idle, sleep, engine service, smoke, loose-wheel slapstick and wake-up. Generated sprites remain prototype artwork. Choose it in Characters; travel follows the same horizontal edge path. Dashboard blank areas receive mouse events and route scrolling into its content; controls retain native hit targets. The Folders view selector no longer wraps its label.
