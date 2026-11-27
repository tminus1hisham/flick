# Critic pre-screen, round 1 (mobile-qa-critic, Opus, 2026-11-26)

VERDICT: FAIL. No direction scores at least 8 on all three phase-2 dimensions. Reel Ledger is KEEP on conditions; Cut / Splice and Afterimage are KILL. Saved by the orchestrator; the critic is read-only.

| Direction | Verdict | Distinct | Hierarchy | Space |
|---|---|---|---|---|
| Reel Ledger | KEEP (conditional) | 7 | 6 | 7 |
| Cut / Splice | KILL | 5 (capped) | 7 | 7 |
| Afterimage | KILL | 4 (capped) | 6 | 4 |

## Reel Ledger: KEEP (conditional)
"00 results" and the fixed ledger gutter carry meaning, extend the approved Quick Look mono reel numbers and keep TV focus geometry stable during Retry.

- Generic or off-concept:
  - The full-player failure drops the ledger and becomes a centred icon, two lines and buttons: today's screen with a backdrop.
  - The Up Next card is the template shared by all three directions.
- Taste conflicts:
  - The slash is used as decoration ("/ Severance", "/ Next").
  - Ordinals are invented: stream rows numbered 01–03, and `04` on a film.
- Hierarchy: in the block notice, "00", the magnifier and a three-line sentence all compete, and the 152 dp minimum overflows at 1.3× text.

## Cut / Splice: KILL
Take away the decorative slash it relies on and what's left is a radius-12 slab with title, body and a red button.

- The slash leads every heading, and on Autoplay it replaces the switch, so the on/off state is lost.
- Radius is 12 on everything: a blacklist hit.
- The icons use the stock "-off" strike.
- The Up Next phone board says "00:24", and the player-board card has two progress fills that disagree.
- The failure screen puts a centred icon over left-aligned text and shows Back twice.

## Afterimage: KILL
The concept depends on artwork that search, catalog and offline notices don't have.

- "Nothing found" over a dune photo is stock imagery.
- Cards sit inside cards.
- The "Play in 10s" pill is the standard streaming-app pattern.
- The aperture and bracket busy marks read as a spinner or as code.
- The Up Next card covers about half the player's height.
- The failure island repeats the frame that is already behind it.
- The 208 dp notice is oversized.

## Findings (ranked)
1. [taste] Decorative slash in all six boards. Keep it only on the selected chip, segment or current-episode marker.
2. [a11y/TV] TV focus is identical to idle in every button matrix. Add the FocusFrame 1.03 lift plus the FocusTint overlay.
3. [ledger/failure] Rebuild the full-player failure as a ledger:
   - Centre a block up to 600 dp wide, with its contents left-aligned.
   - Left gutter: mono "E04" above the cause icon.
   - Column: the sentence, then the cause, then the action cell (Retry primary, Choose another server quiet).
   - Back only in the player chrome.
4. [ledger/hierarchy] Block notices show either the numeral or the icon, never both: "00" for zero results, the icon for errors and offline. Cap the numeral near `cardTitle` size + 1 step.
5. [ledger/ordinals] Show a number only where it is a count or an episode number. No 01–03 stream rows, no 04 on films.
6. [ledger/Up Next] Lead the identity row with mono `04`. Make the full 48 dp Next row the linear fill, with the seconds in a fixed 48 dp cell using tabular figures.
7. [a11y] Inline Retry looks about 32 dp tall. It needs a 48 dp hit area and 48 dp height on phone.
8. [states] Not drawn yet: the catalog "Couldn't load" notice, offline with a Downloads way out, "No streams" with Refresh / Add a source, "Finding next episode…", and the thumbnail-failed Up Next card.

**Combine:** use Reel Ledger as the base, with its sprocket busy mark and stable action cell. Take the broken-reel glyph and the leading-column failure layout from Cut / Splice. Take nothing from Afterimage.
