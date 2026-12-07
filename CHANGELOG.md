# Changes

## 0.8.1

- First public Apple silicon release, with the original Apricot and Mint companions.
- Default update checks to the Petbitty GitHub Releases page.
- Build starter character packs from source without local preview artwork.

## 0.8.0 (build 17)

- Choose a supported output device per app and raise application gain up to 200%.
- Add an opt-in physical battery temperature reading in Settings, Measurements and system balloons.

## 0.8.0 (build 16) — 2026-12-07

- Configure the Dashboard shortcut hold duration and pick a custom shell and tab color.
- Keep native app audio at 100%, apply attenuation on demand, and add reset, retained mute levels and current output display.
- Correct double-counting of speculative memory and show sampled trends and available battery time estimates.

## 0.8.0 (build 15) — 2026-12-06

- Reworked motion for all 41 cartoon packs with four or five walking poses, drawn settling and sleep/wake transitions, and a front-facing turn pose.
- Sync walking cadence to horizontal travel and display size. Keep the last travel direction while resting.
- Render every updated pack through the production sprite loader and animation player.

## 0.8.0 (build 14) — 2026-12-06

- Added 41 cartoon cat and dog packs to the 12 existing companions.
- Added character name search. The existing companions remain at the top of the gallery.
- Use aligned, fixed-grid atlas cells for the new artwork. Corgi has 16 drawn poses, and the other new packs use two walking poses plus seated and sleeping holds.

## 0.7.0 — 2026-11-15

- Enter region selection immediately via Command+Shift+2; movable compact Area/Screen toolbar and independent Video toggle.
- Stop silent recordings from the menu bar; exclude app controls and the video menu bar from capture.
- Repair annotation drag ownership, add Select/move/resize/delete and independent callout-target handles.
- Add configurable callout pointers/tips, selected-object style/text changes, bounded Undo/Redo and expanded canvas with transparent/preset/custom backgrounds.
- Keep full composition through Copy/Save/OCR/Pin and bounded previews with revision-aware invalidation.

## 0.6.1 — 2026-10-29

Updated2026-11-14 without version/build bump: adjustable Soft Corners, full/custom walking range, CmdShift2 screenshot/silent-video capture, scalloped annotation editor, local OCR and session Dashboard pins. Preserve numeric Balloon timing drafts/caret until commit. Screenshots memory-only until Save; temporary video requirements and limits are disclosed.

Updated 2026-10-30: Add Dewdrop the dolphin with swimming, jumping, diving, bubbles and floating sleep; twelve companions. Preserve jump height and clear apex margins. Same version/build.

Updated 2026-10-30: Favorite Folders now orders List and Thumbnails by Date Modified, newest first. Large folders retain the newest500 across the directory, with background cancellation and bounded retained rows. Version/build unchanged.

- Make Dashboard hosting receive blank-area mouse events and route scrolling to its content, preserving native controls.
- Hide the redundant Folders View label so it cannot split over two lines.
- Add Chubby Beetle: smug white cat in an orange/cream car, with driving, sleep, service, smoke and wheel-trouble clips. Eleven bundled companions.


## 0.6.0 — 2026-10-29

- Match the carry hover Balloon to the scalloped cream/peach Dashboard and center the Media player.
- Add Image & Link Tools and Favorite Folders tabs to the existing modifier-hold Dashboard.
- Drop local images to resize by one dimension, genuinely compress, convert native formats or losslessly edit/remove standard metadata. Create sibling files with requested suffixes and safe collision numbering.
- Add explicit free is.gd link shortening, with bounded responses and visible provider disclosure.
- Save five folder bookmarks with list/image-thumbnail browsing, background bounded enumeration, open/Finder actions and reference-only removal.


## 0.5.0 — 2026-10-29

- Match the approved scalloped cream/peach Balloon, layered edge, pawprint details and horizontal pill tabs. Replace unreliable plain tab targets with full-bounds native buttons and a key-eligible panel.
- Read real Music/Spotify artwork with bounded validated image loading, cache and stale-response cancellation; retain paused metadata.
- Replace the music-only volume tab with an opt-in Core Audio process-tap mixer for audio-producing apps, including browser clients. Atomic gain, mute restoration and failure/device cleanup; no audio saved or uploaded, driver or paid service.
- Disable unavailable audio routes and state protected/exclusive/device-format limitations instead of showing fake controls.


## 0.4.0 — 2026-10-29

- Add a pinned cream/peach Dashboard Balloon with pawprint tiles and Measurements, Files, Media and App Volume tabs.
- Hold Option+Command for two seconds to open; choose alternate modifier chords in Display. Release-to-rearm prevents accidental reopening. Close with ×.
- Freeze travel immediately, keep the panel anchored independently of animated poses, defer ordinary Balloons and preserve saved size/position/mode.
- Add explicit Music/Spotify transport and per-app volume read/apply/mute controls, serialized with metadata reads and guarded by connection/running state. No universal browser/app mixer or audio recording.


## 0.3.1 — 2026-10-29

- Collect repeated file drops from multiple locations directly on the character, with gentle temporary growth and a file-count badge.
- Hover to inspect filenames, drag the whole character/batch or an individual filename out. Keep references on cancelled/rejected exports; accepted sessions remove only the exported snapshot. Original-file operations belong to the destination.
- Keep Settings double-click access while carrying; pause travel and defer Balloons during file interaction.
- Show the actual media player beside title/artist. Add separately enabled running Spotify support alongside Music, with serialized reads and stale-request cancellation. Browser media remains unsupported.


## 0.3.0 — 2026-10-28

- Add Going Merry with waves, Toffee the capybara, Sprout the seedling spirit, Pudding the cream slime and Puff the soft petal-spined hedgehog. Preserve the original five packs and per-character placement.
- Join Balloon body/tail into one material shape; coordinate messages through a bounded priority queue with Focus/context/source controls and optional routine cap.
- Add reference-only File Shelf, Focus/rest timers, tasks/reminders, wellness prompts, notes/vocabulary, clocks, moods and daily summaries.
- Add conditional rules, quick actions, Shortcuts and bounded local JSON message extensions.
- Add opt-in cached weather/location, read-only Calendar, Apple Music and conservative selected-folder download notices. Permissions and supported-adapter limits are documented in docs/companion-tools.md.
- Keep older records manageable with Show all controls. Reject invalid rules and avoid false completion when a download destination already existed.
- Verify all ten characters, isolated store/service fixtures, native settings controls and real AppKit Balloon behavior.


## 0.2.1 — 2026-10-25

- Adjust vertical placement with a slider, signed point input and one-point Lower/Higher buttons. Remember each character's position separately, including imported characters.
- Choose the physical screen bottom or the area above the Dock. Align visible idle feet to the screen bottom while compensating for transparent image padding and size changes.
- Move open balloons immediately with the character. Keep the pet reachable when saved positions exceed the current display's bounds.
- Place balloons below the character near the screen top, with an upward-pointing tail.
- Preserve older preference files, including the previous Dock-distance value. Verify native settings editing, persistence, five-character ground alignment and real desktop-window movement.
- Expand System Info from four to ten individually selectable categories: add swap, network throughput, awake time, thermal pressure, power source/Low Power Mode and CPU load average. Include used/total GiB in RAM balloons. Preserve previous selections; new categories start off. No privileged helper or paid service.

## 0.2.0 — 2026-10-25

- Add Pebble, a cream snail with a caramel shell, seven actions and a slow crawl.
- Play frame-specific rhythms, preserve fractional time and finish action cycles before transitions. Play/stretch finish once; sleep and wake use complete sequences.
- Add settling/rising and turn artwork for the original four characters; ease movement and synchronize gait with speed. Honor custom turn durations.
- Draw on the display clock, prewarm sprite frames and alpha bounds, and preserve the exact pose across Pause/Resume.
- Keep balloon bodies steady with a flexible attached tail. Show five companions in a three-column gallery.
- Extend optional pack metadata while retaining legacy FPS behavior. Add core, native-window, settings and rendered animation coverage.

## 0.1.2 — 2026-10-24

- Set system balloon intervals in seconds, minutes or hours, and visibility duration in seconds, from either Balloons or System Info.
- Preserve intervals shorter than one minute across restarts while retaining existing settings compatibility.
- Honor the chosen repeat interval without random timing variation; skip overlapping rounds.
- Verify native settings input, unit conversions and persistence in an isolated SwiftUI host; include a rendered timing-page example in the README.

## 0.1.1 — 2026-10-24

- Exclude neighboring-pose pixels inside a character's bounding rectangle. Isolate connected character silhouettes while preserving their antialiased edges.
- Clear transparent drawing surfaces before rendering each character frame.
- Anchor balloons to the visible character artwork, including shorter sleeping poses, rather than the transparent sprite canvas.
- Scale balloon width, photo height, typography and padding with the character. Recalculate an already visible balloon when size changes.
- Fit the balloon window to its actual content and point its tail toward the character, including at display edges.
- Avoid repeatedly reordering and resizing unchanged desktop windows.
- Refuse local builds that would overwrite the currently running app.
- Report test failures as normal nonzero exits. Earlier PetbittyChecks assertion failures produced macOS crash/restart reports.
- Add full-atlas diagnostics and AppKit runtime tests for automatic system/photo balloons, expiry, recurrence, hiding and resizing.
