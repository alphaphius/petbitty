# Daily companion tools

Petbitty 0.5.0 is a local preview. Optional integrations start off. The core app, timers, shelf, notes and rules do not need an account or server.

## File Shelf

Drag files/folders directly onto the character as often as needed: new drops append to the existing pile, including files from different locations. Repeated drops of the same original are deduplicated; different originals with the same filename remain separate. The character grows gently by 12% while carrying references, shows a count badge, and returns to the saved size when empty. Saved size/opacity/position remain intact. Reduce Motion applies the size change immediately.

Hover over the character for about 0.35 seconds to open a nearby bounded list. The pet pauses travel during interaction and other Balloons defer; move into the list to keep it open. Drag the character or **Drag all** to export the current available batch; drag a filename for one item. The list also has reference-only Remove buttons. Full original paths appear in filename tooltips. Missing originals remain manageable but cannot be exported. Double-click still opens Settings. Click-through temporarily accepts pointer interaction over the carried character and native file drags; transparent canvas space otherwise remains click-through.

The app keeps bookmarks, not copies. Up to 100 file/folder references are persisted on this Mac. Open/Reveal operate on the original. Remove/Clear deletes references only and never trashes, moves or deletes original files. Native destinations choose from supported copy/move/link operations; Petbitty itself never deletes originals to simulate a move. A successful accepted native session removes only its exported snapshot, preserving references added later. Cancelled/rejected drags retain references. AppKit reports acceptance for the session as a whole; it cannot prove that an arbitrary receiving app consumed every URL in a batch. Use Finder for batch file organization, and check destination results. Transfers into apps such as mail editors may attach/import rather than move files.

**File Shelf** in Settings and **Open File Shelf…** in the menu remain available as alternate management routes, with native Drag all/filename handles. Security-scoped access stays active for the outgoing session. Dropping on the character does not automatically open another window.

## Focus, reminders and personal content

Daily Tools contains work/rest timers, one-off or repeating reminders, tasks, optional rotating eye/stretch/water prompts, local notes/vocabulary imports, world clocks, mood history and a daily summary. Focus timers and pause state survive restarting. A work deadline starts one break and records one completed session; missed periods never create a burst of fictional completed sessions. Repeating reminders use elapsed minute intervals and skip missed rounds. Tasks/notes/reminders are bounded at 500/100/200 records; Show all exposes older management rows. Mood history keeps up to 1,000 local check-ins. Summaries count only actual saved tasks, completed Focus sessions and mood entries, not unobserved work activity.

Focus keeps the companion stationary and dims it without overwriting size/opacity/movement preferences. It defers routine messages; time-sensitive reminders can still display outside quiet hours. Normal restores saved movement. Relax slows travel. Meeting/Presentation hide the character and balloons for the chosen duration and return automatically. Menu bar Normal Mode restores access at any time. Profile-changing and Shortcut rules do not override a manually selected Meeting/Presentation mode.

## One balloon queue

Manual actions respond immediately. Automatic messages share a bounded priority queue; pending duplicates retain their newest content. Expired messages are discarded. **Modes & Rules → Message priorities** can leave a source Automatic or assign Quiet/Normal/Important. The routine hourly cap starts Unlimited to preserve existing balloon intervals; set it explicitly to limit chatter. Time-sensitive/Important messages bypass that cap, but never bypass quiet hours or hidden meeting/presentation modes. Focus and direct file interaction defer routine interruptions. Calendar reminders expire shortly after their event starts; disconnected services cannot display queued private data. Message duration follows the existing system balloon Hide after control; photo duration stays independent.

The body and pointer are a single joined material shape with one border. The pointer flips upward when the pet is near the top. Visible-art bounds and the stable idle ground coordinate the pet, its scaling and balloon attachment.

## Weather and city

Use a manual city or coordinates, or explicitly choose Use Current City. No location manager is started by opening Settings. On macOS26 the app uses MapKit geocoding; macOS14–25 use CoreLocation's compatible geocoder. Current City is a one-shot update: continuous home/work geofencing is not implemented. City-change rules run after an explicit current-city update.

The adapter uses [MET Norway Locationforecast](https://api.met.no/weatherapi/locationforecast/2.0/documentation), free including commercial use under [CC BY 4.0 and its service terms](https://api.met.no/doc/TermsOfService). MET requires an identifying contact URL/email. Enter a real project/profile/contact address before enabling requests; Petbitty does not invent a publishing URL. No API key, paid Apple membership or application backend is needed. Coordinates sent to MET are rounded to two decimal places. Forecasts are cached for at least30 minutes with model/check times; old/offline values are labelled Cached and are not presented as live observations. Optional numerical fields are range-checked and bad cache data is ignored.

The first adapter provides temperature, condition, humidity, wind and next-hour rainfall when supplied. Feels-like temperature and precipitation probability are not supplied by this adapter. Rain alerts use fresh next-hour precipitation data, not an invented probability. Services have their own availability and fair-use conditions; the app cannot guarantee a provider's future operation.

## Calendar, music, downloads and actions

- **Calendar:** explicit Connect requests the macOS permission EventKit requires to read events. Petbitty itself only reads the next24 hours; it never edits or uploads events. Each recurring occurrence has a separate reminder identity. Available HTTPS meeting URLs can be opened explicitly from Settings or a balloon.
- **Media:** separately enable Apple Music or Spotify in Connections. Each may request Automation permission. Only running, playing apps supply a title; messages show `Music · Title — Artist` or `Spotify · Title — Artist`. An absent artist is omitted. If both are playing, Music takes priority. Reads are serialized off the animation thread. Disconnect cancels queued reads and discards stale results/errors; an AppleScript call already started cannot be interrupted. Browser video and other players remain unsupported. Live player permissions/Spotify reads still require user-side validation.
- **Downloads:** choose a folder explicitly. A detached, read-only snapshot observes `.download`, `.crdownload` and `.part` names. A completion is reported only when an observed partial with no pre-existing final destination disappears and its final file appears. Existing destinations, cancelled transfers without a final file, and `.aria2` sidecars do not produce completion claims. Transfers too fast to observe between polls can be missed. No percentage or byte progress is guessed.
- **Quick actions:** configured web/file URLs or Apple Shortcut names appear in Connections and the menu bar. They run on an explicit selection or a rule you create; there is no arbitrary shell-command field.

## Rules and first extension format

Rules support battery/CPU/disk thresholds, Focus start/completion, fresh rain, explicit city changes and a local hour. Actions are a message, profile, saved photo or named Apple Shortcut. Rule values are validated for the selected action; photos must belong to the saved list. Photo rules also respect the photo-balloon switch. Cooldowns persist and prevent repeated triggers. Rule edits and integrations remain local.

Message extensions are bounded local JSON data, not executable plugins or remote scripts:

```json
{"id":"gentle-words","name":"Gentle words","messages":["One small step is enough.","Take a moment to breathe."],"intervalMinutes":60,"enabled":true}
```

Import through Modes & Rules. Maximum64KB, 100 messages, 400 characters/message, 30 packs. This first extension format adds content; third-party executable actions and arbitrary data-source plugins are future work. Character folder imports remain supported separately.

## Verification boundaries

Portable checks cover queue ordering/caps/coalescing, timer and reminder persistence, malformed data, file reference safety, forecast decoding/cache and download detection. Actual AppKit fixtures cover scheduled balloons, Focus/reminder arbitration, file receipt, temporary presentation return, native selectors/switches and rendered Settings pages. Native Show all switches expose formerly hidden records; native rule selectors retain valid typed values. SwiftUI custom-button presses were not driven through the unavailable external computer-use helper; model actions and real event-loop outcomes are tested separately. Personal Calendar/Music/Location permissions, a live MET forecast with a real contact, physical multi-display transitions and Finder-to-pet dragging across all source apps still require user-side validation. No such private permission was exercised to create screenshots.

## Pinned Dashboard

Hold Option+Command for two seconds or use the menu. Alternate modifier chords are in Display. The pawprint Dashboard stays pinned until ×; the companion stops immediately and retains its saved movement mode. Ordinary Balloons defer. The panel uses a stable idle footprint; poses do not move the window. Scroll Measurements for every selected category. Hidden modes temporarily suppress the pinned panel with the character.

Files reuse the same shelf/export lifecycle. Media shows source/track and explicit previous/play-pause/next controls for connected running Music/Spotify. App Volume reads the app level explicitly, lets you move its slider then Apply, and offers Mute. No automatic writes, system volume change, capture or driver. Other apps/browser audio remain unsupported. Live private permissions/playback/audio outcomes were not tested.

## 0.5.0 correction

The approved image now governs the scalloped layered shell/pawprint/native pill design. Native click fixtures exercise actual down/up event delivery across each tab, including whitespace and redraws. Media uses real embedded Music artwork or the exact Spotify URL, with bounded image decoding/streaming/cache and cancellation. No artwork is invented when a provider cannot supply it.

App Volume now uses a separate opt-in Core Audio process-tap mixer for audio-producing applications, including browser processes. macOS14.2+ and system audio permission are needed; no driver or paid account. The previous Music/Spotify-only volume description above is historical. No audio is saved or uploaded and no microphone stream is enabled. Default-output Float32 PCM is supported; protected/exclusive clients/unusual layouts may be unavailable and are labelled. Stop/failure tears down routes to restore normal output. Live capture/permission/device playback has not been exercised by automated checks.
