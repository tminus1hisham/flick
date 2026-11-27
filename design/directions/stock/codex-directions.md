I recommend **Cut / Splice** as Flick’s default: its strong action hierarchy and compact slabs translate well across phone, TV and Windows.

All three directions retain Afterglow’s palette, Manrope styles and existing `monoStyle`. Dimensions below are dp; heights are minimums.

**Shared button and interaction contract**

| Variant | Treatment | Size and padding |
|---|---|---|
| Primary | `accent` fill, `onAccent` label | 48 high, minimum 112 wide, 16 horizontal padding |
| Secondary | `surface2` fill, `textPrimary` label | Same dimensions as primary |
| Quiet | `textPrimary`; quiet fill on hover/focus | 48 target, 12 horizontal padding |
| Danger | `danger` fill, `background` label | Same dimensions as primary; explicit destructive wording |
| Icon | `textPrimary` glyph; play uses `playBg` / `playFg` | 48 target; Windows retains 32 visual |

Every variant supports:

- **Pressed:** whole control scales to 0.97 on pointer-down, 120 ms; release 90 ms. No ripple.
- **Focused:** quiet background feedback; TV retains 1.03 lift. Following `RULES.md`, white outlines remain reserved for media cards and episode rows.
- **Disabled:** 38% opacity, disabled semantics.
- **Busy:** measured width and height hold; label or icon morphs into the direction’s progress mark. Original fill remains. Announce “Retrying”; suppress duplicate activation.
- **Input:** keyboard/remote activation skips press animation. Desktop hover requires a fine pointer. Phone primary actions use `selectionClick`.

Labels use `FlickText.button`; notice sentences use `cardTitle`, causes use `body`, episode labels use `metadata`. TV uses existing `FlickTv` typography and 64 dp action targets.

**Shared motion**

| Event | Timing and behavior |
|---|---|
| Press / release | 120 / 90 ms, `Cubic(0.23, 1, 0.32, 1)` |
| Notice entrance / exit | 180 / 120 ms, opacity plus 8 dp rise |
| Error → busy → content | 180 ms crossfade within the same bounds; optional ≤2 px midpoint blur |
| Up Next entrance / exit | 200 / 150 ms; bottom-right origin, opacity, 8 dp rise, scale 0.96→1 |
| Playback failure entrance / exit | 180 / 120 ms; centred origin |
| Internal sliding elements | `Cubic(0.77, 0, 0.175, 1)` |
| Countdown | 10 seconds, linear; fixed-width tabular seconds |

Any Up Next interaction stops its countdown; it never steals TV focus. Reduced motion removes scale, translation and blur, retaining opacity changes. Countdown progress steps once per second. The brief’s explicit easing takes precedence over the snapshot’s legacy ease-in `curveOut`.

**Copy and recovery paths across all directions**

| Situation | Message | Actions |
|---|---|---|
| Search | Nothing found for “dune” | **Clear search** |
| Catalog failure | Couldn’t load these titles | **Retry** |
| Offline | You’re offline | **Retry**, quiet **Downloads** where available |
| Source timeout | Torrentio didn’t answer · Timed out | **Retry** |
| Empty streams | No streams for this episode | **Refresh**, quiet **Add a source** |
| Playback failure | Couldn’t play this video · This server stopped responding. | **Retry**, quiet **Choose another server**; persistent player **Back** |
| Connection dropped | Couldn’t play this video · Your connection dropped. | Same recovery paths |

Notices announce their sentence and “Retry available” where applicable. Errors carry words and cause-specific icons.

---

**1. Cut / Splice — Recovery presented as a decisive cinematic edit.**

Broad horizontal slabs, a red slash and compact solid symbols give each interruption a clear place in the interface.

**Surface and elevation:** `surface1` slabs with `controlRadius` 12; artwork uses 8. `surface2` separates actions from information. Flat elevation; retain the existing TV lift shadow only.

**Iconography:** compact solid silhouettes with a deliberate diagonal interruption:

- Search: magnifier.
- Catalog/source failure: disconnected server.
- Offline: wifi-off.
- No streams: empty film frame.
- Playback: broken reel; use disconnected server when the cause is a timeout.

**Motion personality:** crisp and restrained. The signature transition is a **sliding slab beneath stationary content**, using the shared movement curve over 180 ms.

**Signature interaction:** Retry’s two separated progress strokes join as the response arrives; the slab crossfades directly into returned content without an extra success pause.

| Component | Specification |
|---|---|
| Button kit | Shared kit, radius 12. Busy mark: two short splice strokes. Foreground follows each variant’s label token. |
| Block notice | Phone width 320; minimum height 144; padding 20. A 3×16 `activeMarker` slash leads the sentence; 24 dp cause icon sits beside the text. Action follows after 12 dp. Background `surface1`; sentence `textPrimary`; cause `textSecondary`. |
| Inline notice | Minimum 80 high, padding 12. Retain source identity at left, sentence/cause centrally, 48-high Retry at right. Empty-stream variant places Refresh and Add a source beneath the sentence, within roughly 104 dp. |
| Up Next | Width up to 360, constrained by 20 dp phone gutters; padding 12. Thumbnail 96×54, radius 8; 12 dp identity gap. Full-height red countdown slab advances underneath the Next label. Footer contains Watch credits and Autoplay. |
| Playback failure | Centred composition, maximum width 560; phone width 320; padding 24. Artwork context remains behind it. Broken-reel symbol occupies a leading column beside left-aligned message and actions. Retry primary; server choice quiet; Back stays in player chrome. |

---

**2. Reel Ledger — Feedback becomes part of Flick’s editorial cue sheet.**

Open surfaces, meaningful reel numbers and aligned action columns keep failure inside the content’s existing structure.

**Surface and elevation:** `background` remains exposed. `outline` is used for structural dividers; `surface1` groups related information. Buttons and artwork use radius 8. No added elevation.

**Iconography:** fine technical linework with squared terminals:

- Search: open magnifier.
- Catalog/source failure: server with an interrupted port.
- Offline: severed wifi arcs.
- No streams: empty sprocket frame.
- Playback: two separated film frames.

**Motion personality:** measured and positional. The signature transition changes **one ledger cell while its column geometry remains fixed**. Content crossfades in 180 ms; numeral changes use a 120 ms opacity swap.

**Signature interaction:** retrying Torrentio changes only its action cell. Source number, cause column and neighboring streams remain stationary throughout recovery.

| Component | Specification |
|---|---|
| Button kit | Shared kit with radius 8 and 16 dp horizontal padding. Busy mark: three sprocket segments advancing in 180 ms steps. Quiet actions align to the same column edge. |
| Block notice | Width 320, minimum height 152; padding 16. A 40 dp ordinal gutter shows meaningful `00` for zero results. Error/offline variants use the cause icon in that gutter. Text and action occupy the adjoining column with 12 dp separation. |
| Inline notice | Minimum 80 high; 40 dp source-number gutter, 12 dp column gap, 12 dp vertical padding. Retry occupies a stable trailing cell. Empty streams uses the text/action columns without inventing an ordinal. |
| Up Next | Width up to 360, padding 12, radius 8. Mono episode ordinal `04` anchors the identity row; thumbnail 96×54. Next occupies a 48-high action row, with a fixed 48-wide seconds cell. Red fill progresses beneath the label; structural seams use `surface2`. |
| Playback failure | Centred ledger, maximum width 600; padding 24. Actual episode ordinal and cause icon lead the context/message column. Retry and server choice align beneath it. On phone, remove the dedicated ordinal gutter when space is tight. |

Reel numbers use existing `monoStyle`. Countdown seconds retain button typography with tabular figures.

---

**3. Afterimage — Keep the film present while recovery occupies a quiet caption surface.**

Cropped cinematic stills and opaque caption trays preserve emotional context through an interruption.

**Surface and elevation:** `surface1` caption islands use `modalRadius` 24; controls use 12; artwork uses 8. Artwork darkening uses `background`. Separation comes from opaque surfaces and spacing, with no added glow or glass treatment.

**Iconography:** rounded optical forms:

- Search: aperture enclosing a magnifier.
- Catalog/source failure: interrupted connection brackets.
- Offline: wifi-off.
- No streams: open aperture around an empty frame.
- Playback: broken aperture/reel.

**Motion personality:** soft optical continuity. The signature transition retains artwork while the caption dissolves over 180 ms, with optional ≤2 px blur only during state replacement.

**Signature interaction:** after successful Retry, the caption island dissolves as moving playback returns. The viewer retains the same artwork context throughout.

| Component | Specification |
|---|---|
| Button kit | Shared kit, radius 12. Busy mark: opposing aperture brackets closing and reopening over 180 ms. White play disc remains the strongest media control. |
| Block notice | Width 320, approximately 208 high; 72 dp artwork strip above a `surface1` caption tray; padding 16. Slash leads the sentence, action aligns beside or below it. Use existing cinematic context; omit artwork where none exists. |
| Inline notice | Minimum 80 high; opaque `surface1` inset with radius 12 and padding 12. A 24 dp connection icon leads sentence/cause; Retry trails. Empty streams uses an empty-frame icon and Refresh / Add a source. |
| Up Next | Width up to 360; padding 12; outer radius 24. A 72 dp panoramic thumbnail leads episode identity, 48-high Next and 48-high footer. Red countdown fill runs beneath the label across the full action surface. On short player layouts, thumbnail moves beside identity at 96×54. |
| Playback failure | Centred horizontal island, maximum width 640; padding 24. A 96×112 artwork crop sits beside message, cause and actions. Phone uses a 56 dp context strip above the caption. Retry primary; server choice quiet; Back remains accessible in player chrome. |

All directions reserve existing content space, allow text to wrap and prioritize actions over decorative artwork at 1.3× text. Flutter verification is still needed for the 360×640 and TV layouts.

**Rendered boards — absolute image paths**

| Direction | Portrait phone board | Landscape player board |
|---|---|---|
| Cut / Splice | [Phone](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-0a4841d5-5c3f-416f-b839-4cf9be4ee8f0.png>) | [Player](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-0b1b142d-d2ac-411b-a6a4-29692377d4c2.png>) |
| Reel Ledger | [Phone](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-77361c66-a214-4ef3-bdf2-2eadea97ab74.png>) | [Player](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-0d5e732f-87cd-4b40-92b0-1ef9f49da507.png>) |
| Afterimage | [Phone](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-62f3c58a-cade-4367-85e7-f3805b6f77fe.png>) | [Player](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-535fe6b2-e979-485b-83cd-c0a00b2a908c.png>) |

The generated boards are visual studies; the written specification governs exact typography, countdown treatment and behavior. I used the supplied documents, ran no shell commands, and left repository files unchanged. Local `CLAUDE.md` and `improvements.md` were inaccessible through the available non-shell tools.