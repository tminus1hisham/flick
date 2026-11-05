# Skip button, auto-skip setting and Up Next timing

Delta to `design/autostream.md`. User decisions, 2026-11-05: a visible Skip intro button; auto-skip is an option in Settings and **defaults to off**; IntroDB fine-tunes Up Next. Replaces auto-skip as the default behaviour. Later the same day, after seeing it on the phone: no message when something is skipped, a translucent button, and the button just above the controls.

## Brief

**Job:** the viewer reaches an intro or a recap and decides, with one action, whether to leave it. Nothing leaves it for them unless they asked for that in Settings.

**Surfaces:** the player on phone (page and media_kit's fullscreen route) and TV; Settings. No new screens.

**Flow**
```
reaches a segment ─► button "Skip intro" ─ tap / TV Up ─► seek to its end
                                         └ ignored ─────► button leaves when the segment ends
seek back into a segment ─► it plays, and the button is offered again
Settings auto-skip on ─► seek as soon as the segment is reached, once
```

**Settings**
| Row | Default | Meaning |
|---|---|---|
| Skip intro button: On/Off | On | Whether to ask IntroDB at all. Off: no lookups, no button, Up Next stays at T-30 s. Same stored key as before (`skipSegments`), so no migration. |
| Auto-skip intros and recaps: On/Off | Off | New key `autoSkip`. Hidden while the row above is off, so the two can't contradict each other. |

**State matrix: the button**
| State | Behaviour |
|---|---|
| Lookup pending or failed, no data, Live, setting off | No button, no message. A lookup is never mentioned. |
| Opening, or the loading title still holding (`StartSettle`) | Hidden; it appears once the video is really playing. |
| Inside a segment | Shown for the whole segment. Stays still whether or not media_kit's controls are showing. |
| Stalled or offline inside a segment | Stays. Leaving is still what the viewer may want. |
| Skip landing (the seek can take seconds on a torrent) | Hidden at once and until the position leaves the segment, so it can't be tapped twice. |
| Segment's end is at or past the video's end | Hidden: that timestamp is wrong for this cut. |
| Tracks panel, a sheet (queue, speed, volume), Up Next card or failure screen over the video | Hidden; back when they close. |
| PiP | Hidden with the rest of the controls. |

**Interaction**
- Phone: a tap, with `lightImpact` on the same frame. Touches beside the button reach the player. Double-tap seek on that side still works outside the button's own rectangle.
- Haptic for tap only; an automatic skip has none.
- Screen readers hear "Skip intro" as a button when it appears. On TV: "Skip intro. Press Up".
- TV: Up skips. Press once, nothing moves focus, nothing steals Select, Left or Right. Key repeat never counts, so holding Up can't run on into the next segment.
- **Nothing announces a skip** (the user's decision): the viewer pressed the button or chose auto-skip, so a message says what they already know. That removes the toast's Undo as well, the only action it ever had. A wrong skip is fixed by seeking back. A screen-reader user hears no confirmation either.

**Allowed to scroll:** Settings already scrolls. The player doesn't.

**Applied**
- `ui-ux-pro-max`: 48 dp targets and a visible label over an icon alone; contrast on a moving video background; loading feedback stays out of the way; no instant state changes.
- `apple-design`: Agency (the viewer decides, and nothing talks over the film about it); Simplicity (one action, named for what it does); Familiarity (TV's Up already means the toast's action; bottom-right is where Up Next lives); Multimodal harmony (haptic on the same frame as the action, nothing for an automatic skip); Spatial consistency (enters and exits along the same short path).
- `emil-design-eng`: entrance from 0.95-ish with opacity, never from nothing; `curveIn`, exit faster than enter; 0.97 press feedback within 100-160 ms; no animation on the keyboard-initiated (remote) action itself.

## Spec

### Placement
- **Phone:** `Positioned.fill` layer inside `_touchControls`, next to `_toastLayer`, so it exists in the page and in media_kit's fullscreen route. `Align.bottomRight`, in `SafeArea`, with `right: FlickTokens.railGap` and `bottom: _barHeight - 8`: the bar is 64 dp with 48 dp buttons centred in it, so this sits on top of those buttons' targets. The first version cleared the whole 100 dp seek band and left about 70 dp of air, which the user rejected. The scrubber isn't under it: on the phone it runs along the very bottom edge, below the bar's buttons. It doesn't move when the controls hide, because media_kit keeps their visibility private.
- **TV:** `TvPlayerControls`, the Up Next card's anchor (`right: insetH + gridPad`), at `bottom: insetV + 92`, just above the bar at 1.3× text too.
- Up Next uses the same corner. The state matrix makes them mutually exclusive.

### Pieces
`lib/screens/skip_button.dart` (visual by Codex):
```dart
/// Null [kind] hides it, with the last label kept through the exit.
class SkipButton extends StatefulWidget {
  const SkipButton({this.kind, this.onPressed, super.key});
  final SkipKind? kind;
  final VoidCallback? onPressed;
}
```
Label `Skip intro` / `Skip recap`. Under TV (`context.tv`) it shows a `Press Up` hint and takes no focus (`ExcludeFocus`, like `PlayerToast`). Tokens only. Translucent (the user's direction): `surface1` at 65%, a 1 dp `textPrimary` edge, `textPrimary` label. The slash sits centred in an opaque `surface1` cell at the leading edge, sized by the marker (Codex, after the critic), because accent on the composited grey falls to about 1.1:1 on a white frame. Light text on it measures at least 4.5:1 over a white frame, the worst case, pinned by a test. Min 48 dp high, fits at 1.3× text at 360×640 and 640×360. Motion: `artworkFadeDuration`/`curveIn` on enter, `stateDuration`/`curveOut` on exit; with `disableAnimationsOf`, the same opacity and durations with no translation or press scale. Haptic belongs to the widget's tap.

`lib/skip.dart`:
- `SkipTracker(segments, {auto})`: `position()` returns null when not `auto`, so nothing moves without the setting.
- `offer(position, duration)`: the kind the button shows now.
- `leaving(kind)`: hides that kind until the position leaves it.
- `startPastIntro(s, start, {auto})`: returns `start` unless `auto`. Otherwise the app would still open past an intro with auto-skip off.
- `outroStart`: also rejects an outro whose end is more than `maxOutroTail` (2 min) from the video's end, on either side.

`lib/state.dart`: `autoSkip` getter + `saveAutoSkip`.

`lib/screens/tv_player.dart`: `onSkip`, `skip` widget. Up takes `onSkip`, on `KeyDownEvent` only, inside `tvSkipOpen` (was `tvUndoOpen`).

`lib/screens/player.dart`:
- `_skipOffer` `ValueNotifier<SkipKind?>`, updated from the position listener, so the button doesn't rebuild per tick and works when paused.
- `_skip(kind)`: the only skip path, for button, Up and auto-skip.
- Gate: `_skips`, not `_opening`, not `_settle.holding`, and the existing "nothing over the video" check.

### Up Next tuning
`upNextAt` picks the earlier of T-30 s and `outroStart`. The card starts a 10 s autoplay countdown, so a wrong outro can cut an episode short; the guards err towards T-30 s, which is what no data gives.

An outro counts when all hold:
1. No `post_credits`.
2. It starts at or after 50% of the duration (filters junk: The Dark Knight 150-210).
3. Its **end** is within 2 min of the video's end, either side. Beyond that it is a different cut (timestamps run past the end, e.g. a sped-up PAL release) or there is content after it the viewer would lose (a long epilogue).
4. It lasts at most 5 min (`maxSkip`). Real series outros run 40-94 s, so a longer one with a start past 50% is junk that would cut the episode short. Only series reach this: a movie has no next episode, so its long credits never open the card.

2 min is a tuning value: real data has previews after the credits (Office S1E1 ends about 112 s after its outro on a 23 min runtime), which are fine to skip, and which a tighter value would throw away. Runtimes in the tests are approximate. Not measured on a stream: this is unit-tested only, because series Up Next can't run against The Kid.

### Motion and copy
| Key | Value |
|---|---|
| Enter | opacity + 8 dp rise, `artworkFadeDuration`, `curveIn` |
| Exit | opacity, same path back, `stateDuration`, `curveOut` |
| Press | 0.97 scale, `stateDuration` |
| Change of segment | label crossfades and the width follows, `stateDuration` |
| Settings row appearing | opens and closes with `stateDuration`, so the page doesn't jump |
| Reduced motion | same opacity and durations; no rise, press scale or size animation |

Copy: `Skip intro`, `Skip recap`, `Press Up`, `Skip intro button: On`, `Auto-skip intros and recaps: Off`.

### Ponytail
- cut: a second "ask IntroDB" row and a third state → Skip intro button row covers it.
- cut: a three-way picker sheet (Off / Button / Auto) → two rows; the second is hidden, so no invalid state and no new sheet.
- cut: TV focusable button with its own scope, ring and return-focus rules → Up acts directly, matching "Press Up to undo". **Differs from Codex's earlier proposal** of a focused state: this has no focus to manage, can't steal focus and takes one press. Claude's call (flow); Codex to challenge in review.
- cut: the skip toast and Undo, at the user's direction → `PlayerToast` keeps only messages for what the viewer didn't ask for ("Switched to 720p"), so its action, TV hint and 12 s screen-reader time went too.
- cut: a dismiss control or timeout on the button → it leaves with the segment.
- cut: filtering on `submission_count`; real single-submission outros are right (Naruto S1E1).
- kept: a separate `leaving` state, because a torrent seek can take seconds and the button would otherwise stay tappable.
- Codex review round 1 (REVISE): long outros bounded and reduced motion made exact, both accepted. TV anchor at 1.3× text: pinned by a test, not assumed. "Up changes meaning while navigating": rejected for the bar, where Up has no other target and the hint stays true; accepted as a gate, so Up acts only when the button shows.
- Critic round 1 and code review (`design/critic/skip.md`): fixed all but three. Rejected: `selected` on the two Skip rows (every other row on the screen is a plain "Name: value"; the auto-skip row is indented instead); renaming "Skip intro button" (the user's own name for it); the button sitting on the scrubber (the phone shows it doesn't).
- kept: the 0.97 press and enter/exit motion, the premium bar.

### Found on the phone
`_toastOnStart` fired on mpv's first position, up to 10 s before a picture, so a toast's 5 s could run out behind the loading title (opening past an intro: first position 14:41:29, first frame 14:41:39, no toast seen). It now waits for the title to let go. The skip toast is gone, but "Switched to 720p" uses the same path. Seen working on the phone with the skip toast before its removal; there is no test, because `PlayerScreen` can't be pumped.

### Tests
Pure logic in `test/skip_test.dart`; `SkipButton` and Settings in `test/player_toast_test.dart`; TV keys in `test/tv_player_test.dart`. `PlayerScreen` can't be pumped, so its wiring was checked on the phone with a temporary probe that maps another title's IntroDB timestamps onto The Kid; never commit one.
