# Swing Capture UI spec (21 Nov)

One look for the iPhone app, the Android app and the review page. The audience is a golfer standing at a range, and the demo video. It should feel calm, premium and exact: white, golf green, generous space, no clutter.

**Hard rule: UI only.** Don't change the swing rule (`SwingDetector`), its settings (`Settings.kt`, the Swift port's constants), the pose scheduler, the camera or encoder path, SwingNet, or the result file formats. The one allowed addition is a read-only `phase` on the detector (below). After the UI work, a video-file run on each platform must find the same swings as before.

## Look

| Token | Value | Use |
|---|---|---|
| Background | `#FFFFFF` | screens, cards |
| Surface | `#F6F6F3` | grouped areas, inactive chips |
| Hairline | `#E4E4DE` | 1 px borders (0.5 pt on iOS) |
| Text | `#141414` | headings, numbers |
| Text secondary | `#6B6B66` | labels, captions |
| Accent, golf green | `#1F6B47` | the one accent: active states, primary button, numbers that matter |
| Accent pale | `#E7F1EB` | tinted backgrounds behind green text |
| Warning | `#B4691F` | heat "serious", errors (text only, sparingly) |
| Danger | `#B3261E` | heat "critical", destructive actions |

- **Type:** the platform system font (SF Pro on iOS, Roboto/system on Android, `-apple-system, system-ui` on the web). Big numbers 34–44 pt semibold with tabular figures; titles 20–22 semibold; body 15–17 regular; captions 12–13 secondary. Sentence case everywhere.
- **Shapes:** cards 16 radius, chips and buttons fully rounded (pill), 1 px hairline borders, **no shadows or gradients**. Spacing on an 8 pt grid; 20–24 pt screen margins.
- **Motion:** 200–250 ms ease-out; cards slide up and fade in. Nothing bounces.
- **Icon:** `design/icon.svg` (exported PNGs beside it): white swing arc and ball on golf green.
- **Copy:** short and plain. "Swing 12 saved", "Step back, your feet aren't in frame", "Session saved". No exclamation marks.

## Phone app (iPhone and Android, same layout)

**Orientation:** detected from how the phone is held when Start is pressed (portrait or landscape), then held for the session. The camera frames, clips and preview follow it. The iPhone's `-portrait` launch option can stay as an override.

**Before Start (setup):**
- Full-bleed camera preview.
- Setup helper as one pill at the top, from the pose the app already runs: "Looking for the golfer…", "Step back, your feet aren't in frame", "Ready" (green). Shown only before Start; it never blocks Start.
- Hitting area: drag a box on the preview (Android already has this; add it on iPhone). A small "Reset" clears it.
- Big round **Start** button (golf green), settings gear (top right).

**During a session:**
- **Status bar** (top, white translucent pill): session time · swings saved · battery % · heat dot (green normal/fair, amber serious, red critical).
- **Phase strip** (bottom, above the button): Address · Backswing · Top · Downswing · Finish. Lights up from the detector's live `phase`. Grey when idle.
- **Swing saved card:** slides up when a swing is saved: "Swing 12 saved" with "Tempo ≈ 3.1 : 1" in green (from the swing's tempo; hide it when null), haptic tap, and an optional soft tick sound. Stays 3 s.
- **Instant replay (bonus B1):** with the card, the saved clip loops muted in a rounded corner card at 0.5× for about 6 s, then fades away. If a new swing arrives, the new one replaces it.
- **Stop** button replaces Start.

**After Stop, session card:** swings, duration, average tempo, battery used, peak heat, clip size against the full video. **Share** exports it as an image. "New session" returns to setup.

**Settings sheet:** sound (on/off, default on), haptics (on/off, default on), hitting area (reset). Nothing else.

**Detector phase:** add a read-only property on `SwingDetector` (Kotlin) and the Swift `SwingDetector`: `phase` = `idle` (SEEK), `backswing`, `downswing`, `follow`. The strip maps them: idle → nothing lit, backswing → Address and Backswing, downswing → up to Top and Downswing, follow → all through Finish. It only reads the existing private state; it must not change any decision. `active` already exists.

## Review page (`tools/review.html`, one page, no install, works on a phone)

Reads a `swings.json` (both the `outputs/` manifest envelope and a device's own file) and its clips folder, as it does now.

- **Session summary:** swings kept / total, duration, average tempo, a small tempo chart across the session (one dot per swing).
- **Gallery:** a grid of swing cards, each showing the clip's frame at impact (seek the video, draw it to a canvas), swing number, time, tempo. Filter chips: All · Full swings · Short finish · Kept · Discarded · Starred.
- **Swing player:** the clip with the 8 events as tap targets under it (jump to each), frame step back and forward, speed 0.25× / 0.5× / 1×, loop. A toggle between the rule's events and SwingNet's (`x_swingnet.events_ms`) when present.
- **Sequence poster:** 8 frames side by side at the 8 events, labelled. "Save image" downloads it as PNG.
- **Coach drawing:** on the player, tools: line, shaft line (a line with a dot at the hands), angle (three points, degrees shown), circle; undo and clear; colours green, white, red. Drawings stay on screen while the video plays and are saved per swing.
- **Keep / Discard / Star** on each swing.
- **Compare:** pick two swings; they play side by side, synced at impact.
- Everything a viewer changes (keep/discard/star, drawings) saves in the browser and exports in the `.reviewed.json`, as now. Export of the picked clips stays.

## What not to add

Shot or practice labels, swing scores or ratings, ball flight, skeleton overlays, voice. None of these are backed by what the app measures.
