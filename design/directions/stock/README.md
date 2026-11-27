# Stock widgets: directions (Codex) and UX critique (Claude)

Codex's full write-up: `codex-directions.md`. Boards: `<direction>/phone.png` and `<direction>/player.png`. All three share one button contract (no ripple, press 0.97 at 120/90 ms, busy holds its width, keyboard/remote activation is not animated) and one copy table.

## 01 Cut / Splice (Codex's pick)
Flat `surface1` slabs, compact left-aligned composition, cause icons with a diagonal cut, and a two-stroke busy mark.

- Strongest hierarchy, and it scales best to TV and Windows. The playback failure (large broken reel, sentence, cause, then Retry / Choose another server / Back) is the clearest recovery screen of the three. Its Up Next (thumbnail, S2 E4, title, red fill under "Next episode … 06 s", then Watch credits | Autoplay) is closest to today's tested layout.
- **Problem: the red slash is everywhere** (every notice, Watch credits, Autoplay). In Flick the slash means *selected* (approved TV direction, `SlashMarker`). As decoration on every notice it stops meaning anything. Keep it off notices and buttons.
- The phone board's Up Next shows "00:24". The countdown is 10 s in whole seconds ("6 s").
- The two-stroke busy mark reads as "– –", a missing value. It needs motion to read as progress, and that has to be confirmed in a prototype.

## 02 Reel Ledger
A ledger with mono ordinal gutters, `00` for zero results and a sprocket busy mark.

- `00` for "Nothing found" is the most Flick-specific idea in the set: it echoes the approved Quick Look reel numbers.
- Numbering stream rows 01/02/03 changes the stream list, which is out of scope. The ordinal on the playback failure ("04") has no clear meaning to a viewer. Elsewhere, ordinals would be invented where none exist (offline, inline errors).
- Its phone Up Next drops Watch credits and Autoplay, so that layout is incomplete.
- The sprocket busy mark (three frames advancing) is the most legible "working" signal of the three.

## 03 Afterimage
Artwork-backed caption islands at radius 24, with aperture icons.

- The playback failure island with the episode still beside the message is the most emotional and calming. The player always has the episode's artwork, so the context is real.
- "Nothing found for dune" over a dune photo invents artwork for a search that returned nothing. That context doesn't exist; drop it.
- The panoramic Up Next thumbnail makes the card taller over the credits.
- Radius 24 islands differ from the app's 12 dp controls, and the aperture icons are less legible at 16–20 dp.

## Claude's recommendation (before the critic)
Use **Cut / Splice** as the base, with three changes:
1. The slash stays a selection marker only, not a notice decoration.
2. Use Reel Ledger's **sprocket busy mark** and its **`00` zero-results gutter** for "Nothing found" only (not for errors or offline).
3. Use Afterimage's **artwork-beside-message playback failure** (the poster/still is real context there). Its radius drops to 12, and the phone layout shows a context strip above the message.

---

## Round 2 (after the critic killed Cut / Splice and Afterimage)
Codex's write-up: `codex-directions-r2.md`. Boards: `r2-*/{phone,player}.png`.

### A. Reel Ledger v2
- All the critic's findings landed:
  - No decorative slash.
  - `00` appears only on zero results.
  - The failure screen is a ledger: an E04 + broken-reel gutter, then a left-aligned column.
  - In Up Next, the Next row *is* the fill, with a fixed `6 s` cell.
- TV focus is now visible (tint + lift).
- Square ledger blocks with `outline` rules read as precise and editorial. Risk: four outlined boxes in a column on one screen would look like a form. In practice only one notice shows at a time, so that's acceptable.

### B. Transport Dock
- The 45/55 split failure screen is good on a wide player but must stack on a phone.
- The dock strip leaves an empty grey track beside a single Retry, which reads as a broken segmented control.
- Block notices have no container, so they float.

### C. Open Gate
- Viewfinder corner marks are the most cinematic, recognisable idea in round 2. On the player failure and the Up Next card they frame the moment well.
- On every inline/stream-list notice the marks are decoration that adds noise at row height.
- The offline glyph `[ • ]` is weak.

**Claude's recommendation:** A (Reel Ledger v2) as the system. I'd also consider C's corner marks *only* on the two player moments (Up Next, playback failure), if the critic agrees they aren't decoration there.
