# Settings: The Dial

Delta to `design/brief.md` and `design/spec.md`. Decided 2026-11-05 by Claude and Codex over two rounds, from the owner's idea of a spinning wheel over a scrollable row of on/off settings. Approved by the owner as a plan. Mockups: `design/directions/settings/` (AI studies; this file governs, not the images).

## Brief

**Job:** someone comes to Settings to change one thing or check one group. They reach any group in at most three swipes, a visible neighbour label moves straight to that group, and a visible toggle changes in one tap. Language lists use a sheet; adding a source uses its form.

**Why it changed:** about 19 controls ran 3 screens at 360x640, as grey buttons with the state written into the label.

**Inventory**

| Stop | Row | Control | Default | Saved by |
|---|---|---|---|---|
| Playback | Autoplay previews | switch | Off | `saveAutoplayPreviews` |
| | Autoplay next episode | switch | On | `saveAutoplayNext` |
| | Skip intro button | switch | On | `saveSkipSegments` |
| | Auto-skip intros and recaps | switch, indented, only while the row above is on | Off | `saveAutoSkip` |
| | Swipe for brightness and volume | switch, phone only | On | `saveSwipeControls` |
| | Intro data provided by IntroDB (introdb.app) | text | | |
| Language | Audio language | opens option sheet; English, Original, then other languages | English | `saveAudioLanguage` |
| | Stereo audio (For TV boxes that play video without sound) | switch | Off | `saveStereoAudio` |
| | Subtitle language | opens option sheet | Automatic (English) | `saveSubtitleLanguage` |
| | Subtitle options | opens a sheet of three switches: Only when the audio is foreign (Off), Forced subtitles (On), Remove sound descriptions (Off); the row summarises what is on | Forced | `saveSubtitlesForeignOnly`, `saveForcedSubtitles`, `saveCleanSubtitles` |
| | Subtitle sample | live preview | | |
| | Text size | stepper, 75 to 200 by 25 | 100% | `saveSubtitleAppearance` |
| | Subtitle background | switch | On | `saveSubtitleAppearance` |
| Sources | Add a source | action, expands the existing form inline | collapsed | `addons.add` |
| | Added by you | Remove, inline Undo | | `addons.remove/restore` |
| | Built-ins (7) | switch; Cinemeta locked | per addon | `addons.setEnabled` |
| App | Maximum quality | opens option sheet: Automatic, 1080p, 720p, 480p | Automatic | `saveMaxQuality` |
| | Viewing history | navigation | | `HistoryScreen` |
| | Check for updates | existing `_UpdateRow` state machine, Android only | | |

Maximum quality sits in App because Playback is full at 360x640 (the user's choice, 2026-11-08). It caps automatic stream choice only (Watch Now, automatic switches, the next episode): `rankStreams` takes the lower of it and the network's own limit, so metered stays at 720p whatever the cap. Like that limit it orders rather than filters, so a release above the cap still plays when nothing at or under it is left, and a release the viewer taps always plays. Key `maxQuality`; Automatic removes it, and an unknown saved value reads as Automatic.

Otherwise no stored key changes, so no migration. Downloads' Wi-Fi only stays in Downloads.

**Flow**
```
Settings tab ─► last stop this session (Playback on launch)
  swipe panels / drag wheel / tap neighbour label ─► next stop
  toggle ─► saved, one tap
  language or Maximum quality row ─► option sheet ─► back on the row
  Viewing history ─► its page ─► Back returns to App, focus restored
  Add a source ─► form inline, keyboard ─► dial hidden, paging locked ─► submit or dismiss keyboard
```

**State matrix**

| State | Playback / Language | Sources | App |
|---|---|---|---|
| Loading | none: values are local and synchronous | none for local rows; `Checking link…` on the button | static skeleton bar while checking |
| Empty | n/a | `No user-added sources` row | n/a |
| Error | inline under the control, with Retry; the row shows the confirmed value | existing inline error per source; link errors under the field, text kept | inline in the update row, Retry |
| Offline | no different: all local | link check reports `Couldn't reach it` | `Couldn't reach GitHub` |
| Success | value changes in place, words and switch together | row fades in; Remove gives inline Undo | `You're on the latest version.` |

**Allowed to scroll:** Sources always, and Language by about two rows at 360x640 since Stereo audio and Subtitle options. Playback and App fit 360x640 at normal text and may scroll only when text grows or an error line is showing.

**Interaction**
- Sheet only for the language lists. No dialogs or snackbars.
- Selection haptic on each stop commit and on a toggle.
- The drag is never the only way: neighbour labels are tappable, and flat tabs replace the arc where dragging isn't available.

### Applied
- **ui-ux-pro-max:** Dragging Movements (WCAG 2.2 single-pointer alternative: tappable labels and flat tabs). Gesture Conflicts (swipe is not the only route; dial sits above the nav, away from the system gesture bar). 48 dp targets, error near the field, state not by colour alone.
- **apple-design:** direct manipulation, and one source of truth for position so motion stays interruptible. Hint in the direction of the gesture (rim moves as panels move). Rubber-band or hard ends from platform physics. Agency: one tap, no confirmations. Grouping and mapping: controls next to what they change (sample above size and background).
- **emil-design-eng:** rarely-used surface may animate, but stays under 300 ms. `easeOut` on entry. Exact properties only: rotation repaint plus label translate, no layout. Reduced motion means instant, not absent feedback. Respond on press.

## Spec

### Screen
`SettingsScreen`: `Scaffold` with the existing 48 dp `AppBar('Settings')`; on TV `TvSurface(title: 'Settings')`. Phone body, top to bottom: `Expanded(PageView)`, then the dial strip. The shell's `NavigationBar` sits below.

Budget at 360x640: status 24, app bar 48, panel about 404, dial 84, nav 80.

### Dial (`lib/kit/dial.dart`)
Local coordinates, width `w`, height 84:
- `R = 300`, fixed at every width; `centre = (w / 2, 306)`; rim apex at y = 6. At 360 the rim reaches y = 66 at the edges; on wider phones it runs on and the strip clips it. Painting and hit testing are clipped to the rim's circle within the strip, so no label target reaches into the nav and a touch above the curve reaches the row behind. Narrower than 360: flat tabs.
- Stops 24° apart. Minor ticks every 2°: 4 dp inward, 1 dp stroke. Major tick at each stop's angle: 8 dp, 2 dp stroke.
- Labels at radius 270, always upright, centred in 108x48 dp slots. The selected label keeps a full 48 dp target. Selected `textPrimary`; neighbours `textSecondary`, solid, no fade. Colour lerps with `|i - page|`. Manrope `FlickText.button` size, scaling with text.
- Fixed index: a red slash (`accent`), about 3x12 dp, at the apex. It does not rotate; the rim does.
- `outline` for rim and ticks, `surface1` below the rim, nothing above it: the round dial lies over the panels' foot, so rows pass behind the curve rather than ending on a straight cut. Panels pad their ends by the strip's 84 dp (as bottom `MediaQuery` padding), so a list's last row still ends above the rim, and an error line scrolls clear of it. Flat tabs stay a plain bar below the panels. 1 dp `outline` rule at the bottom of the strip. No gradient or glow.

```
θᵢ = (i − page) × 24°
x  = w/2 + 270·sin θᵢ
y  = 306 − 270·cos θᵢ
```
`dialLabelCentre(i, page, w)` is pure and tested. At 360 and rest: selected (180, 36), neighbours (70, 59) and (290, 59).

**Position:** `PageController.page` is the only source. The rim is a `CustomPainter(repaint: controller)`; labels sit in an `AnimatedBuilder`. Before the controller has clients, use its `initialPage`.

**Drag:** horizontal drag on the strip calls `controller.position.drag(start, onCancel)`, forwarding update deltas and release velocity, both scaled by `pageWidth / (300 × 24° in radians)`, so one stop of finger travel along the rim is one page. Dragging right moves toward the previous stop, as panels do. `PageScrollPhysics(parent: ClampingScrollPhysics())` supplies snap and hard ends; from rest a fling moves one stop. The gesture arena locks direction, so vertical scrolling on Sources never becomes paging.

**Tap:** a neighbour label animates with `sheetDuration`, `curveIn`; `jumpToPage` when `disableAnimationsOf`. Tapping the selected label does nothing.

**Semantics:** accessible navigation swaps in flat tabs (below), but it reflects touch exploration, so Switch Access and Voice Access keep the dial. Each label within 1.5 stops of the page is therefore a node with the flat tabs' semantics; labels further off are clipped off the strip and excluded. The rim and slash have none. Real Switch Access behaviour is still a device check.

### Flat tabs
`SettingsStops`: four tabs over a 1 dp `outline` rule with the red slash under the selected one. Each is at least a quarter of the width and 48 dp tall and grows with text; the row sits in a horizontal scroll view, so if the labels no longer fit four equal columns it scrolls rather than truncates, and the focused tab is revealed. Used when `context.tv || MediaQuery.accessibleNavigationOf(context) || height < 480 || width < 360 || textScale > 1.6`: the dial's labels have fixed 108x48 slots, and Manrope fits them up to 1.6. Semantics: `button`, `selected`, label `Language, tab 2 of 4`. On phone they sit where the dial sits; on TV above the content.

### Panels
- `AutomaticKeepAliveClientMixin` on each, so scroll offset, the form draft and Undo survive a stop change. Every panel is scrollable.
- **`ToggleRow`** (extracted from `_switchRow` in sources.dart): whole row is the target; title, optional subtitle, words `On`/`Off` in `metadata`, then the existing 40x24 switch. The words cross-fade in the thumb's 120 ms (at once under reduced motion). Switches sit at the right of their 48 dp box and chevrons are moved out by their glyph's 8 dp inset, so switches, chevrons and the stepper share one right edge at the gutter. `MergeSemantics` with `toggled`. It is the ledger row: minimum 64 dp (88 on TV), divider `outline`.
- **Auto-skip:** indented by `railGap` (12 dp), opening and closing with the shared `Unfold` (fade and size, at once under reduced motion), parent off removes it and leaves its stored value. The Sources add form opens with the same `Unfold`.
- **Choice row:** title, current value beneath, chevron. Opens `_choose`: a sheet of house rows, the current option marked by the slash and bold text, flagged selected in a mutually exclusive group for TalkBack, and scrolled into view when the sheet opens (the remote starts on it).
- **Subtitle sample:** fixed 104 dp box on `surface1`, radius `controlRadius`, `Text('Sample subtitle', style: subtitleView(appearance).style.copyWith(fontSize: 18 * size / 100))`, centred, the same scale the player panel uses, with its full background or outline. `TextScaler.noScaling`, because it stands in for video captions. Fixed height so the rows below don't jump; a test renders all six sizes without clipping and without shrinking. `ExcludeSemantics`: the size and background rows state the values.
- **Text size stepper:** `−`, value in `monoStyle`, `+`; 48 dp each; ends disabled at 75 and 200. For TalkBack it is one adjustable node: label `Subtitle text size`, value `100 percent`, with only the available increase/decrease actions; the visual minus, value and plus are excluded from semantics but stay separate touch and TV focus targets. Failure keeps the old value, inline Retry. On TV `−` and `+` are separate focus targets, so Left/Right moves between them and OK steps; no adjustment mode. This uses existing tile styling, not a new kit component.
- **Sources:** `SourcesList` extracted from `SourcesScreen`, used by both. `Add a source` is a 48 dp action at the top; pressing it reveals the existing `_form` and focuses the field on phone. On TV the field waits for Down and OK, because focus never lands on a text field unasked. Form text survives collapse, and the form closes on success. "Added by you" sits directly under the action, above the built-ins, so a source just added is seen arriving rather than appearing off screen.
- **App:** Maximum quality (choice row), Viewing history, then `UpdateRow` on Android. `UpdateRow` says `You have <version>` when the platform reports it, waits as a static skeleton (spoken as `Checking for updates`) before there is progress to count, and shows a failure as an `InlineFailure` with Retry under the row.
- **Failure text:** `_notice` moves to under the failing control, with Retry re-running the same attempted write, not rereading the displayed value. The existing `_saving` guard serializes writes, including size and background, which share one key. The row shows the attempted value during the write, which takes milliseconds, then the confirmed value if the save fails; there is no pending state, so a failure reads as the value returning. SharedPreferences updates its cache before writing, so `Settings.restoreSaved` reloads from storage after a failure. Each new failure is announced once through a polite live region naming the control, its confirmed value and that Retry is available. Focus stays on the initiating control, and Retry is the next actionable item.

### Keyboard
Read from `View.of(context).viewInsets` in `didChangeMetrics`, because the shell's outer `Scaffold` removes the keyboard from this screen's `MediaQuery`, so `MediaQuery.viewInsetsOf` is always 0 here. While typing: the dial sinks away through `Unfold` (instant under reduced motion) and `PageView.physics` is `NeverScrollableScrollPhysics`. Back dismisses the keyboard (system), which restores both. No separate editing state.

### TV
- Tabs with `FocusFrame`; focus on a tab selects it. Panels in `IndexedStack`, so hidden panels can't take focus or expose semantics. The ring moves at once; the newly selected panel fades in over `artworkFadeDuration`. The fade restarts on every committed stop change, including revisits, without recreating panel state, so it wraps the `IndexedStack` rather than rekeying a panel. Instant with reduced motion.
- Rows use `FocusFrame`, `RevealArea`, `tvReveal`; ring per `FlickTv`.
- Keys: Left/Right on tabs changes stop; inside a panel they never do, moving only between explicit row actions, and OK toggles. Removing a focused source moves focus to its Undo (existing). Down enters the first row. Up from the first row returns to the selected tab. Left from the first tab reaches the rail through the existing shell behaviour. Down at the end stays.
- Back: a sheet closes first; otherwise the shell's existing contract applies, content to the rail's selected item, as on every other tab.
- Initial focus: selected tab. Never a text field.
- Rail `Sources` tab stays; duplication already exists. Flagged for later.

### Motion
| Moment | Value |
|---|---|
| Rim and labels during drag | 1:1 with `page`, no duration |
| Snap and fling | `PageScrollPhysics` |
| Label tap (a full-width panel travelling) | `sheetDuration`, `curveIn` |
| Switch, words | `stateDuration` |
| Auto-skip open/close | `stateDuration`, `curveIn` |
| Language sheet | `showFlickSheet` existing |
| Reduced motion | `jumpToPage`; switch and auto-skip instant |

### Ponytail
- `cut: first-use swipe hint and its flag → visible, tappable neighbour label`. Add if the device check shows people miss it.
- `cut: angular drag, custom settle, one-stop fling → position.drag + PageScrollPhysics`.
- `cut: link editing mode → viewInsets check`.
- `cut: "not saved · Review" notice on another page → failures stay on their panel, which is kept alive`.
- `cut: TalkBack overlay of invisible tabs → render the same flat tabs`.
- `cut: illustrated still behind the sample → plain surface with the real caption style`.
- `cut: header "01 / 04" count and index numbers → the rim already shows position`.
- `kept: painted rim and ticks, because the wheel is the owner's explicit request and the premium bar`.
- `kept: live subtitle sample, because a size change has no other visible effect here`.
- `kept: hiding the dial while typing, because it would otherwise sit on the keyboard and take the form's room`.
- Panels always permit vertical scrolling; the no-scroll fit at normal text is a tested target, measured after real insets, never a clipping constraint. Arithmetic: Playback 5×64 + credit 40 = 360 of 404. Language 3×64 + Stereo audio's 75 + 104 + gaps 24 + 2×64 = 523 of 404, so Language scrolls by its Stereo and Subtitle options rows at 360x640 (the user placed both on 2026-11-08: Stereo beside the audio it changes, the three subtitle switches behind one row; tested to scroll no more than those two rows). TV rows are 88 dp, so TV panels scroll under D-pad reveal. Both fit. App 2×64 + the update row fits (tested at 360x640 with Maximum quality). Sources on the allowed list.

### Codex review, round 1
Accepted: three-swipe wording; fixed radius with clipping (not Codex's centred 360 viewport, which would leave the rim ending in mid-air on a 393 dp phone); clipped hit regions; scaled velocity and clamped ends; attempted-value Retry; full caption treatment with a six-size test; TV Left/Right rules; TV panel fade; measured fit.

Rejected, with reasons:
- `120 ms` for a label tap: that token is for state changes. A full-width panel crossing the screen in 120 ms reads as a glitch; 280 ms is under the 300 ms limit.
- Explicit `editingSource`, Done action, hiding the shell nav: the keyboard already covers the nav. With a hardware keyboard or after dismissing it, paging resumes and the draft survives in kept-alive state, so nothing is lost. TV has no paging.
- `Saving…` beside the value: shared_preferences writes finish in milliseconds, so it would only flash.
- Settings-level `not saved · Review` notice: a failed local write is rare, the error stays on its kept-alive panel, and the row keeps showing the true value.
- TV size adjustment mode: two plain focus targets do the same with no mode to exit.
- `A story stays.`: copy is the UX lead's. `Sample subtitle` says what it is and also fits on one line at 200%.
