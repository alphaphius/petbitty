# Animation metadata

Existing manifests with `actions` and `fps` continue to work. Source image rows/columns start at zero. The engine keeps one consistent canvas and anchor for a character; transparent padding must remain around all poses.

Optional fields:

```json
{
  "speedMultiplier": 0.5,
  "clips": {
    "idle": {"row":1,"frames":[0,1,2,1],"durations":[0.8,0.2,0.15,0.2],"loop":true}
  },
  "transitionImage": "transitions.png",
  "transitions": {
    "walk>idle": {"row":0,"frames":[0,1,2,3],"durations":[0.1,0.1,0.12,0.16],"loop":false},
    "walk>walk": {"row":1,"frames":[0,1,2,3],"durations":[0.08,0.1,0.1,0.08],"loop":false}
  }
}
```

- `frames` lists source columns in playback order. Repetition/reversal is allowed. Each corresponding `durations` value is seconds; lengths must match. Maximum 128 entries; each hold is 0.02–10 seconds.
- `row` must fit the manifest's `rows`; source frames must fit `columns`. A separate transition image uses the same grid dimensions and is included in the imported folder. Without `transitionImage`, transitions use the main sheet.
- Transition keys use known actions separated by `>`. `walk>idle` settles; its reverse supplies rising unless `idle>walk` is explicit. `walk>walk` is a right-to-left edge turn; the app mirrors the sequence for a left-to-right turn. Turn timing follows its durations.
- Actions are `walk`, `idle`, `sleep`, `eat`, `groom`, `play`, `stretch`. Play and stretch finish once. Changes wait for the current clip boundary; a queued change does not interrupt an active transition. Unrelated actions route through neutral idle.
- If `stretch` exists, its source row should begin in the sleeping pose and finish in neutral idle. The engine uses this row forward to wake and backward to sleep unless explicit transition metadata overrides it.
- `speedMultiplier` ranges from 0.1–2; omitted means 1. It changes travel speed. Walking playback follows velocity, including easing at starts/stops.
- Explicit clips keep their exact holds. Without them, walking uses `1/fps`; other default action rhythms scale by `8/fps`.
- Safe plain filenames are required for both image fields. Image/manifests retain the main README's size and path restrictions. Custom packs use their authored grid rather than concept-art segmentation.

Bundled original artwork is retained. The four original characters share a new transition atlas; Pebble's turn is in its own eighth row. Mochi's removed waving row is never mapped or played. Generated source prompts and selected-frame notes are in [animation-asset-prompts.md](animation-asset-prompts.md).

`defaultFacingLeft` is optional (default false). Set true when the authored body sheet faces left; the app mirrors it for rightward travel. It describes body artwork only and does not change transition-atlas orientation. Going Merry uses this flag.

`preserveCellPosition` is optional (default false). Bundled, segmented packs can set it to true to preserve each body's vertical offset from its authored cell bottom, useful for jumping out of water. The common canvas includes the highest lifted body plus clear margins. Existing packs retain bottom alignment; custom packs already keep authored grid positions. Dewdrop uses all eight source rows, including a separate jump turn, with explicit sleep/wake clips.
