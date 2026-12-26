Created [episodes-resume.html](design/mockups/episodes-resume.html): a fixed **1280 × 800** player canvas with the Episodes panel open, followed by the five-state button strip. File creation verified; browser rendering was not verified. No repo files were read.

**Design: a quiet resume ledger.** Current progress is compact, Next gets the largest target, and the remaining episodes form a continuous list. Artwork supplies atmosphere without introducing nested cards.

```text
                      440 dp
┌──────────────────────────────────────┐
│ Episodes                         ×   │  title / close
│ Season 2          8 episodes      ˅   │  season selector
│──────────────────────────────────────│
│ / NOW PLAYING                        │
│ 03 · A light across the water        │
│ Continue watching        32:07 left  │
│ ━━━━━──────────────────────────────  │
│                                      │
│ ┌──────────────────────────────────┐ │
│ │       spoiler-hidden image       │ │
│ └──────────────────────────────────┘ │
│ / Next                          ▷│  │
│ 04  The other shore                  │  entire block activates
│                                      │
│ REST OF SEASON 2           6 episodes │
│ [thumbnail] 01  Low tide              │
│ ━━━━━━━━━   ✓ Watched                │
│──────────────────────────────────────│
│ [thumbnail] 02  The long way home     │
│ ━━━━━━━━━   ✓ Watched                │
│──────────────────────────────────────│
│ [thumbnail] 05  The signal            │
│             Airs Dec 11              │
│                    ↕ scroll          │
│ Spoilers hidden         Esc to close │
└──────────────────────────────────────┘
          transport remains below
```

**Geometry — desktop**

All measurements are dp; the mockup uses one CSS pixel per dp.

| Element | Exact layout |
|---|---|
| Shared side-panel shell | Episodes **and Subtitles**: width `min(440, viewportWidth − 48)`, right `0`, top `0`, bottom `128` |
| Shell at 1280 × 800 | `x840, y0, w440, h672`; square outer corners |
| Panel padding | Horizontal `24`; top `27` |
| Title row | `48` high; title vertically centered; close target `48 × 48` |
| Season selector | `48` high; `4` below title row; horizontal padding `12`; radius `12` |
| Header divider | At `y139`; `1` high |
| Scroll viewport | Top `156`, bottom `28` from shell bottom |
| Now playing | `80` high |
| Next block | `16` below Now; `156` high; full content width |
| Next thumbnail | `88` high, radius `8` |
| Next text | `68` high; top padding `8` |
| Remaining-season heading | `16` below Next; `24` high |
| Episode row | `64` high; vertical padding `8`; thumbnail/text gap `12` |
| Row thumbnail | `80 × 45`, radius `8` |
| Footer | Bottom `8`; line height `16` |

Use the same shell, header alignment and padding for Subtitles. This deliberately replaces its current 360 dp width and the Episodes panel’s 12 dp header padding.

The player keeps its supplied geometry: top content inset `48 / 27`; bottom controls left/right `58`, bottom `37`. Timeline height `4`, gap to transport `12`, transport height `48`, button spacing `8`. Panels stop above this zone.

**Tokens and typography**

Use only the supplied palette, including alpha variants:

- Shell: `surface1 @94%`; leading divider: `outline`.
- Barrier: `background @25%`, behind the panel and transport.
- Season selector: `surface2`.
- Primary text: `textPrimary`; supporting text: `textSecondary`.
- Progress and slash markers: `accent`.
- Watched check: `success`; release date: `warning`.
- No shadows or artwork-derived colours.

| Style | Font / size / line / weight |
|---|---|
| Player title, panel title | Manrope `20 / 26 / 700` |
| Current and Next episode title | Manrope `16 / 22 / 700` |
| Episode row title | Manrope `14 / 20 / 600` |
| Buttons / Next label | Manrope `14 / 20 / 700–800` |
| Section labels | Manrope `12 / 16 / 700`, tracking `1.2` |
| Metadata | Manrope `12 / 16 / 500` |
| Panel time | Roboto Mono `12 / 16 / 500` |
| Standard time style | Roboto Mono `14 / 20 / 500` |
| Main transport time | Roboto Mono `16 / 20 / 500` |

Episode titles truncate to one line. Accessible labels retain the full title.

**Player button states**

Every icon target remains `48 × 48`, with a centered `20 × 20` icon. Remove hover enlargement, InkWell splash, highlight and focus fill.

| State | Appearance |
|---|---|
| Rest | `textSecondary`; transparent |
| Mouse hover | `textPrimary`; unchanged geometry |
| Mouse pressed | `textPrimary`; icon scales to `0.92`; target stays fixed |
| Keyboard/remote focus | `textPrimary` plus paired accent slashes |
| Disabled | `textSecondary @38%`; no activation or focus |

The focus signature is **two SlashMarkers**, each `3 × 16`, leaning 20° right. In target-local coordinates: left marker `x3`, right marker `x42`, both `y16`. They bracket the icon without enclosing it. On TV, the paired red marks and primary-colour icon provide a stronger signal than a single small slash.

Track input modality explicitly. Pointer-down hides the keyboard marker immediately, even if Flutter retains logical focus. Keyboard navigation or remote input restores it. Never paint a persistent mouse-focus backdrop.

The open Episodes button uses a separate `3 × 8` accent slash centered at its bottom edge. This means “panel open”; it does not imply keyboard focus.

Play/pause keeps its `48`-radius disc silhouette with a `1` dp `outline` border and transparent interior. Apply the same states.

Tooltips appear after `500 ms` hover or keyboard focus; dismiss on activation, pointer exit or focus loss.

**Panel behaviour and data**

- Opening selects the playing season and starts the scroll viewport at Now playing, with Next fully visible. Playback continues.
- Promote current and next episodes out of the remaining list; never duplicate them.
- Remaining rows retain episode order. “Rest of season” counts only these rows.
- Now playing shows progress and remaining time, rounded up to the next second. Progress is clamped to `0…1`; never infer watched status from percentage.
- Next is the immediate successor in normal episode order. Do not automatically interleave Specials.
- The whole Next block is one action and one focus stop.

When browsing another season, show `SEASON N · N EPISODES` and its chronological rows. Show Now and Next independently only when each belongs to that season. Collapse absent sections completely. A season containing neither starts directly with its rows; the fixed season selector preserves orientation.

For 20+ seasons, the selector opens an anchored, full-content-width `surface2` list, maximum height `288`, with `48` dp options. Scroll the selected option into view. Label season zero **Specials**; order it before numbered seasons. One season still uses the same selector geometry.

For progress and availability:

- ThumbnailProgress is `4` high: `background @60%` track, accent fill.
- Watched thumbnails use **55% artwork opacity**, full progress and a success check plus “Watched”.
- Partial rows show actual progress and remaining time.
- No progress data means “Not started”; omit invented runtime.
- Unreleased episodes remain visible, disabled, with **“Airs Dec 11”**; include the year when it differs from the current year. If Next is unreleased, retain its prominence but disable activation.
- Unknown release date: “Release date unavailable”; no speculative availability.

Hide spoilers applies to **every unwatched thumbnail**, including Next and unreleased episodes: `ImageFiltered` with sigma `16`, clipped inside the artwork radius. Keep labels and progress outside the filter. Null images use a static `surface2` placeholder. Loading images use static skeleton blocks; no shimmer or spinner.

**Opening, errors and focus**

On activation, replace the target’s secondary line with **“Opening episode…”**, announce it as a live status, and prevent duplicate launch requests. Keep the panel open until playback succeeds.

On failure, restore the target and insert an accent-coloured error directly below the season selector: **“Couldn’t open episode. Try again.”** Use `14 / 20`, vertical padding `8`; expand the fixed header and move the scroll viewport down by the error’s measured height. Preserve the scroll anchor and focus. Activating the episode retries.

Escape, close and barrier click dismiss the panel and restore focus to its invoking button. Keyboard focus enters at Next when playable, otherwise the first available episode; initial scrolling still includes Now and Next. Tab stays within the panel; remote up/down follows visual order.

Desktop episode focus uses a `2` dp inset accent outline. **TV episode focus uses the reserved textPrimary 3 dp outline with a 3 dp gap**; allow 6 dp painting clearance. TV metadata is at least `14 / 20`: increase Now to `92`, Next to `176`, rows to `72`, and let the list scroll.

**Motion**

- Panel entrance: horizontal translation from its width to zero, **240 ms, easeOutCubic**.
- Exit: reverse translation, **180 ms, easeOutCubic**.
- Barrier opacity follows the panel duration.
- Hover brightness and focus-marker opacity: **120 ms, easeOutCubic**.
- Press dip: **60 ms, easeOutCubic**; release: **120 ms, easeOutCubic**.
- Season changes, errors and loading text replace in place without animation.
- Reduced motion: all transitions are instant, including panel position and barrier; replace the press scale with immediate `textPrimary @80%` icon opacity.

Implement with standard Flutter layout, scrolling, focus, semantics, image filtering and animation widgets; no new packages are needed.