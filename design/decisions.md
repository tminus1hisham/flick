# Decisions (ponytail gate + UX review of Codex's visual layer)

## Ponytail ultra, UX
- cut: Discover masthead "Discover" title → the search field is the header, profile avatar on its right. The tab label already says Discover; saves 56dp so ~2 poster rows show at 360×640 instead of ~1.5.
- cut: a separate Streams route for movies → streams inline on the movie's Title page.
- cut: per-stream detail screen → a tap plays.
- cut: addon catalogue browser (`addon_catalog`) → paste a manifest URL, as Stremio's "Add addon" field.
- cut: "Sources" entry in the profile sheet → the "Sources" button on Title/Streams and the "Add a source" empty state already reach it at the moment it is needed.
- cut: "Choose a video" stage when the stream names its file (fileIdx) → auto-play that file.
- kept: Discover as a 5th tab, because Browse is the Jellyfin library; mixing addon titles into it breaks "where am I". 5 is the bottom-nav limit.
- kept: inline Undo after removing a source, because removal is otherwise silent and irreversible without re-finding the URL (Agency).
- kept: catalogs from installed addons as extra chips, because it is a filter over manifests already fetched (a few lines).

## Ponytail full, code plan
- kept: 4 new files (addons.dart, discover.dart, title.dart, sources.dart); D2 and D3 share one stream list widget in title.dart.
- reuse: NetImage, Skeleton, friendlyError/ErrorState, monoStyle, scrims, chip/input/button themes, existing page transition.
- no new packages: `http` + `shared_preferences` cover the protocol and persistence.
- new tokens: only `FlickTokens.streamQualityWidth` (60) and `streamMonoStyle` (from Codex).

## Rejected from Codex's proposal
- Restyling the shell NavigationBar (marker above icon, no pill) for Discover: changes every tab's look, out of this feature's scope. Discover uses the existing themed bar.
- Trailing chevrons on stream rows (in the D3 render, not in Codex's written spec): the written spec wins, no trailing affordance; the whole row is the target.
- "|" separators in telemetry (D3 render): use the "·" of the movie render, matching the app's metadata lines.

## Accepted deviations from build-mobile hard rules (pre-existing app)
- The app has no `lib/kit/`, no presets and no theme changer; it went through the earlier UI revamp, not this pipeline. The new screens use no stock dialog, snackbar, picker or spinner at all, so no kit is needed for them. Kit + presets are a separate job.
- `gates.py` already fails on the existing files (theme in lib/theme.dart, Colors.* in older screens). Gate for this feature: zero hits in the new files.

## Bundled addons (user request 2026-10-29: "addons come full package")

Source: github.com/stremio/stremio-official-addons `index.json`. stremio-core's `Profile::default()` installs exactly this list (`addons: OFFICIAL_ADDONS`). Every endpoint probed live on 2026-10-29.

| Addon | Gives | Flick |
|---|---|---|
| Cinemeta | catalogs, title + episode metadata | **bundled**, locked on (as Stremio: `protected`) |
| Public Domain Movies | a movie catalog + torrent streams (`infoHash`, `fileIdx`) | **bundled**; also our legal end-to-end torrent test (The Kid, 1921, 1080p) |
| WatchHub | "where to watch" streams (`externalUrl`: Netflix, Rakuten, …) | **bundled**; rows open the service's app or site (Android intent via the existing Kotlin channel, no new package) |
| OpenSubtitles v3 | subtitles per video id | **bundled**; subtitles in the player (auto-pick device language, switch/off in a player panel) |
| OpenSubtitles (legacy v1) | old subtitles protocol | skip: superseded by v3 |
| YouTube | `channel` catalogs, `ytId` streams | skip: needs a YouTube extractor; media_kit can't play a ytId |
| Local Files | needs Stremio's desktop server on 127.0.0.1:11470 | skip: Flick's Downloads tab already plays local files |

Bundled addons ship as manifest snapshots in code, so they work on first launch with no fetch. Cinemeta is locked; the other bundled ones get an on/off switch on Sources (no remove/re-paste needed). User-pasted addons keep remove + Undo.

Not bundled: third-party torrent indexers (Torrentio and similar). None is part of the Stremio org; Stremio leaves them to the user, and Flick does the same via "Add a source".

## Optional sign-in / guest mode (2026-10-29, design/guest.md)

User decisions: comments left out (no backend); favourites + likes on Jellyfin for Jellyfin titles and on the device for Discover titles; first launch keeps Login with "Continue as guest".

- cut: comments → no store exists (Jellyfin and addons have none).
- cut: Home/Browse/Search for guests → hidden; guest shell is Discover + Downloads, no dead tabs.
- cut: lock badges on gated toggles → normal off state, gate on tap.
- cut: Favourites screen/tab → Discover "Favourites" chip + Home "Favourites" row.
- cut: dislike → like on/off only.
- kept: resume intent (the tapped action completes after sign-in), because re-tapping after a detour is the main soft-gate friction.
- kept: guest Downloads tab, because old downloads must stay playable.
- added: `lib/kit/sheet.dart` (`showFlickSheet`), the first kit piece: the gate and the guest profile sheet open through it, so new files have zero gates.py hits. Older sheets still call showModalBottomSheet directly.
- override of Codex (guest-visual.md): Detail toggles sit **below** Play/Download, not above. Play stays the primary action by the title (Netflix's Play, then My List order).
- override of Codex: the Title row is a small `_Saving` widget, not an inline ListenableBuilder, to keep `_hero` readable.
- ponytail: device favourites not keyed per account; Home's Favourites row refreshes on pull, not on return from Detail.

## Buffering overlay (2026-10-30, design/buffering.md)

Codex spec review: REVISE, REVISE, APPROVED (round 3).
- cut: three-stage spine in the player (Finding peers / Preparing / Filling) → one Starting phase; the Torrent screen already shows peer discovery and the player can't tell the stages apart honestly.
- cut: artwork under a scrim → player black; addon Items carry no artwork.
- cut: percentage number → rail plus words.
- cut (Codex): decorative 3 dp marker on the panel → none; red is reserved for measured progress.
- kept: Offline phase, because endless "Buffering" on a dead network is the confusion being fixed; one native `online` method, no package.
- kept: 600 ms delay before a mid-play stall shows, so Wi-Fi hiccups never flash a panel.
- kept (Codex): reserved 48 dp action slot, so "Try another source" appearing never recentres the panel.
- changed (Codex): opaque `surface1` panel instead of translucent; offline hides stats instead of showing a fake 0.0 rate; progress never forced to full on resume.
- ponytail: Jellyfin playback keeps media_kit's spinner and its 1.5 Mbps prompt; the overlay is addon-only.
- critic round 1 FAIL (space 6): reserved action slot cut → card above centre (`Alignment(0, -0.3)`) growing with `AnimatedSize`; Codex's fixed-top pin overflowed at 1.3× text, so the plain Align stays (the card's top moves ~22 dp when the button appears, animated).
- critic round 2 FAIL (craft 7); user chose fix + a 3rd round. Codex (UI lead) chose `streamMonoStyle` for peers/speed numbers over Manrope tabular figures, for consistency with the Torrent screen's telemetry; RobotoMono's wide decimal ("1.8") is accepted as the mono voice, as on the Torrent screen.
- button height is a 48 dp minimum, not fixed: a fixed height clipped the label's descenders at 1.3× text.
- critic round 3 PASS (distinct 8, hierarchy 9, motion 8, craft 8, states 9, theme 9, a11y 8, space 8). Fixed after: rail dims to 40 % with a fade; the panel is out of focus/semantics while the tracks panel is open. Left open (follow-up): the rail switches from filled to the unknown rail without a fade if progress resets to null after offline; mono decimal spacing.

## Up Next (2026-10-30, design/upnext.md)

User: Jellyfin and addon/torrent series; Autoplay switch in the player (card + addon tracks panel), device setting, default on; Netflix timing (card at T-30 s or Jellyfin's Outro marker, 10 s countdown, skips the rest). Codex spec review: REVISE, REVISE, APPROVED (round 3).
- cut: post-play takeover, synopsis/runtime on the card, "Are you still watching?", Previous episode, Next for Jellyfin offline, a settings screen.
- kept: resolve prefetch when the card appears; fallback to the next episode's stream list when no stream shares the bingeGroup (a wrong release is worse than one tap).
- override of Codex: the card always sits above the bottom bar's band (64 + 12 dp) and never moves; media_kit 2.0.1 keeps the controls' visibility private.
- Codex review: stepped countdown (1 s ticks, no tween) instead of a pause-aware interpolation; no press scale or resolving cross-fade; one guarded commit (pause, resolve, pop only if still the current route); typed `AddonNext` results; Wrap footer for 1.3× text.
- known: subtitles centred at the bottom can sit under the card's left edge during the last 30 s (usually credits).
- Review round (2026-10-31, code review FAIL then PASS-WITH-NITS; QA critic FAIL round 1: motion 6, distinct 7, states 7):
  - Episode handoff (Claude, UX): episode screens open on `EpisodeRoute` (lib/kit/route.dart). Moving on pops the player and torrent start screen with no exit animation (`popForNext`), and the next episode fades in over the background (`artworkFadeDuration`, `curveIn`), so the old stream list never shows. Back from it is a plain fade.
  - Override of Codex: the countdown seconds use the button font with tabular figures, not `monoStyle` (RobotoMono's space read as "6  s").
  - A failed thumbnail now removes the image and its gap (spec), via `NetImage.onError`.
  - The torrent start screen titles itself with the episode ("Slow Horses · S1 E3 · …") instead of "Stream a link". Its stock AppBar and raw file path stay: a redesign of that screen is a follow-up for Codex, not part of Up Next.
  - Leaving media_kit fullscreen (on its own or when the card appears) re-applies immersive landscape; media_kit's default showed the bars and unlocked rotation.
  - media_kit 2.0.1 never rebuilds its button bars on a theme change (inverted `updateShouldNotify`): anything in a bar that changes after the first build must listen for itself (the Next button does).

## TV (2026-10-31)
- Overrode Codex: the focus ring appears in 0 ms (D-pad moves are high-frequency keyboard actions; emil-design-eng "never animate keyboard-initiated actions"); only the poster lift animates (100 ms).
- Overrode the critic's 18 dp poster gap: 12 dp, so five posters fit the 768 dp content area; posters are derived from the width (140×210 at 960) to leave ring clearance.
- Codex spec review closed after 3 rounds at REVISE on two points: the Title height sum (Codex's 498 was an addition slip; it is 398) and the lazy-list boundary (answered with an index fallback, spec revision 3).
- Ponytail cuts: no hero/backdrop on Discover, no Quick Connect/LAN discovery (no Jellyfin), no Miruro on TV, no goldens, no separate TV APK, low-RAM tuning only as a Phase C experiment.
- TV Anime (step 3): Discover's TV header, outlined chips and grid, minus the Movies/Series switch and Search (Kitsu only, no Miruro). The grid starts one row higher than Discover's. The empty state keeps the phone copy ("No anime catalogs are switched on.") with Discover's "Add sources" action. Rail glyph: Codex picked `Icons.local_florist_outlined` (blossom; runner-up `auto_awesome_outlined`, which reads as "recommendations"); the critic (round 1) found its petals solid, heavier than the rail's line glyphs, so it is `filter_vintage_outlined` (`animeIcon`), the same flower in lines, also the empty state's icon; the phone bottom bar keeps `animation_outlined` for now.

## 10-second seek (2026-10-31, design/seek.md)
- Buttons: back 10 s · play/pause · forward 10 s replace media_kit's playlist skip buttons (no-ops here). Stateless, because of the frozen-bar bug.
- media_kit's `seekOnDoubleTap` stays off: its indicator is a private grey widget with raw colours and no theme hook. Double tap is ours: a raw `Listener` (outside the gesture arena, so media_kit's tap/drag gestures still work) over media_kit's controls, injected through `Video(controls:)` so it also exists in media_kit's fullscreen route. Ripple state is a `ValueNotifier` for the same reason.
- Codex review round 1 (accepted): tap qualification (one pointer, slop, long press, cancel); the burst side becomes an opaque absorber so later taps don't flash the controls; bands are the real bar bounds, and the bottom band includes media_kit's 36 dp seek bar.
- One seek per burst, 400 ms after the last tap, counted from `_pos` (open() reports 0 until mpv seeks). Torrents clear piece deadlines once per burst.
- Override of Codex: the ripple's total uses the button font with tabular figures, not `monoStyle` (same reason as the Up Next countdown).
- Ponytail cut: no running total under the bar buttons (it would need a notifier in a frozen bar); a button tap shows the side ripple instead.
- Out of scope: TV / D-pad and keyboard arrows, a configurable length, swipe-to-seek.
- Review round 1 (2026-10-31; code review FAIL, QA critic FAIL: distinct 6, hierarchy 7, motion 7, craft 7, states 7, theme 8, a11y 8, space 7, from code only):
  - Both found the ±10 buttons inside the side thirds (media_kit's Spacers stretch the middle row to full width), so a double tap on a button seeked twice. The group now has a fixed width and the no-seek middle is never narrower than it (`seekMiddle`, pinned by a test that fails with plain thirds). The absorber uses the same geometry.
  - The ripple sits between the control bands, so the bars and the time stay readable. Buttons ignore taps and TalkBack while buffering (media_kit fades them out but keeps them tappable).
  - Codex redesigned the ripple: edge glow, segmented accent rim (the Buffering rail's stepped motif), number-led label, slide-in total, fade-out-then-in side switch.
  - Accepted (Claude, UX): the Up Next card covers most of the forward ripple; the card owns that corner in the last 30 s.
  - Burst logic moved into `SeekBurst` (tested). Logged, not fixed: a stale position event right after a burst seek (seek.md, Known gaps).
- Review round 2 (2026-10-31; code review PASS-WITH-NITS; QA critic FAIL: distinct 8, hierarchy 8, motion 7, craft 8, states 8, theme 5, a11y 8, space 8, now with headless renders in design/critic/seek/):
  - Theme 5 was contrast: the label sat half off the scrim (1.8:1 over a white frame). The scrim is now a plateau under the whole label; measured on renders over a near-white frame: text ≥ 5.4:1 (1.3× text, outer corner), icon 6:1 (07, 08). Override of Codex's stops, values from the critic.
  - Motion 7 was the rim hard-cutting: the newest segment now lights over `stateDuration` (test pins it, also under reduced motion: a colour change).
  - Raw 48 on the play button, a split doc comment, raw 64 in the Up Next padding: fixed.
  - Code review nits: double-tap window from the first release to the second press (like Android, tested); the no-seek middle widens by uneven side insets (media_kit's fullscreen pads by a cutout, tested); the 36 dp band is described as a margin. Accepted: a ±10 button press opens a burst (seek.md).
  - After two failed critic rounds the pipeline hands the next step to the user: a third critic round, or accept.
- Phone pass (2026-10-31, Redmi Note 11 Pro, The Kid torrent via Torrentio/YTS, positions read from the seek-bar thumb, ±1.5 s): one forward tap +10; three forward taps 0.9 s apart +29.2, three back −30; double tap with the controls hidden +9.7 and the controls stay hidden; a 4-tap side burst +29.2 with the ripple showing "30 s" and 3 rim segments; a double tap on the forward button +20.9 (two presses, no extra from the tap layer); left double tap −10.4; after the fullscreen button, double tap +10.4.
  - Two bugs found there and fixed: (1) mpv can report the pre-seek time just after a seek, so the next press counted from it (`SeekBurst.current`, tested); (2) the buffering guard on the ±10 buttons swallowed every press made during mpv's brief buffering after the previous seek. The buttons now stay tappable while buffering and only leave TalkBack (Claude, UX: reverses the critic's round-1 finding 5).
  - QA critic round 3 PASS (distinct 8, hierarchy 9, motion 8, craft 8, states 8, theme 8, a11y 8, space 8); its nits (stale total flash on a new burst, a stale comment) fixed.

## Automatic streaming (2026-11-04)

User decisions: free sources only, no debrid or scrapers; keep torrents with a one-time IP notice (chosen over requiring a VPN or removing torrents); Watch Now plays automatically; the source list stays under More Info; "Try another source" removed; IntroDB auto-skip. Spec: `design/autostream.md`.
- Merged with Moviepire (2026-11-05): automatic lookups (Watch Now, fallback, next episode) use `Addons.autoSources`, which leaves Moviepire out, so a verification page only opens on an explicit action. A tapped Moviepire stream plays through the starter; Retry resolves a fresh link there and keeps the position. If that lookup fails, the player shows the error instead of moving to another stream.
- Critic round 2 fixes (2026-11-05, at the user's choice, before phone acceptance): every fix was specified by the critic's report, so no new visual language went to Codex. Added by Claude beyond the report: the error's secondary line names what failed without "addon", and doesn't claim a connection problem for a timeout or a server error; Retry ignores a second tap while its button fades out; the slash sits on the first line of a wrapped error heading.
- Overrides of the approved plan, each because recorded measurements or the data model required it:
  - Switch limits: 15 s for a stall as planned, but 30 s after a seek and 60 s while opening. Recorded cold starts take 21 to 83 s and uncached seeks up to 20 s, so 15 s would switch healthy streams.
  - The 720p limit on metered networks stays even with a measured speed, so a fast connection can't spend a data allowance on large files.
  - Phones stay at 1080p; Android TV may reach 4K once a measured speed sustains it.
  - Watch Now opens the latest unfinished episode, otherwise the first. "Next unwatched" isn't possible because history only keeps unfinished videos.
  - Next episode without a binge match now chooses the best stream instead of opening the stream list.
- Codex: visual layer of `PlayerToast` and the notice sheet. Claude moved Undo inline with the message, because a separate row costs too much height over video in landscape.
- Found by tests while building: race losers were marked as tried, so a later switch had nothing to move to. Only winners and real failures count now.
- Title-only loading (2026-11-05, the user's direction, overrides the panel in `design/buffering.md`): Discover and Anime loading and buffering show only the title's logo, cover or name, centred on screen, with its existing fill and sweep. No card and no status words on screen; a screen reader still hears the status. Offline keeps "Waiting for connection" and "Playback will resume automatically." as text under the title, because a stopped title would otherwise look like a hang (Claude, UX). Live keeps its card, heading and sport scene, and Watch Now's error keeps its card.
- Phone check fixes (2026-11-05, Claude, no new visual language): Starting holds until playback has moved 1 s, since mpv pauses to buffer right after its first position. Cancelling a Moviepire lookup is not a failure, so it returns to the prompt. The Title page gets a solid bar only once content scrolls under it, leaving the artwork clear at rest. Native provider pages use Afterglow colours and Manrope through `FlickDialog.kt`. A stream row with no release text names the title rather than repeating its quality.
- HLS connection reuse off for all playback (2026-11-05, measured on the phone, see `CLAUDE.md`): ffmpeg's `http_persistent` cost a reconnect wait per segment on Moviepire's CDN.
- Found on the emulator: the silent early stop recorded in Phase 4 (2026-10-30) has its root cause confirmed. mpv never goes idle under keep-open, and the last frame's position report cancelled the check. Both fixed in the shared stop check, so offline and Miruro playback benefit too. A frozen position with no buffering report now counts as a stall.

## Skip button (2026-11-05)

Spec: `design/skip.md`. User decisions: a visible Skip intro button; auto-skip is a Settings option, default off; IntroDB tunes Up Next. Overrides the auto-skip default in `design/autostream.md`.
- After seeing it on the phone, the user: no message when something is skipped, because the viewer is in control of it. Translucent, like Netflix's, and just above the controls. Undo only existed in that toast, so it went too; seeking back replaces it. Worked from the user's description, not compared with Netflix itself.
- TV: Up skips directly. Codex first proposed a focusable button with a focused state; Claude cut it as focus to manage for no gain, and matched what Up already did. Codex's round 1 objection (Up changes meaning while navigating) was rejected for the bar, which has no other Up target, and accepted as a gate: Up acts only while the button shows. Codex: REVISE, then APPROVED at round 2.
- Codex's visual was an opaque light card. The user's translucent direction replaced its colours directly, without another Codex round; layout, slash, motion and press are still Codex's.
- Codex's review added the outro length limit: a junk outro starting past 50% could otherwise start an autoplay countdown early.
- The first "two rows" reading of Settings holds: Skip intro button (the old `skipSegments`, no migration) and Auto-skip, hidden while the first is off.
- Found on the phone: a toast raised on mpv's first position could expire before there was a picture. Toasts now wait for the loading title to let go, which matters for "Switched to 720p".

## Settings: The Dial (2026-11-05)

Spec: `design/settings.md`. The user asked Claude and Codex to decide on a spinning wheel over a scrollable row of on/off settings.
- The literal wheel is rejected by both: 19 stops, hidden values, radial labels colliding at 1.3×, and nowhere for a text field or unlimited addons. Only 4 of the old controls were plain on/off.
- Codex's first pick, a board of summary cards that open into sheets, was rejected by Claude: it is a settings template with index numbers, and it turns a one-tap toggle into four steps. Codex changed its vote after that pushback.
- The wheel survives as four stops, and the user's row as a row of panels. Known cost: no single view of every value, accepted on a rarely visited screen.
- Codex moved the dial to the bottom for thumb reach, kept neighbours in solid text, and gave TV flat tabs.
- Claude overruled Codex's review on: 120 ms for a full-width panel slide (reads as a glitch, kept 280 ms); a `Saving…` state (writes take milliseconds); an explicit editing state with Done (the keyboard check covers it); a page-level "not saved · Review" notice; a TV size adjustment mode (two focus targets do it); the sample's poetic copy.
- Found while building: added sources sit above the built-ins, or a new one would land off screen. TV Back goes straight to the rail, the same as every other tab, not the plan's tab first. No version row, because reading the version would need a package.
- App updates moved from Sources to Settings > App, so the `/sources` route and the TV rail tab no longer show it.
- Merged 2026-11-06 at the user's request with the critic's FAIL standing: `design/critic/settings.md`.

## Player tools (2026-11-06)

Spec and cuts: `design/player-tools.md`.
- Codex hit its usage limit until 2026-11-08 23:08 before reviewing the spec or building the visual layer. The user chose for Claude to take the UI role for this batch. The QA critic still gates it, and Codex re-reviews `lib/screens/player_tools.dart` and the spec once it is back. No Codex verdict exists yet.
- One tune button and a sheet rather than five more bar buttons: the phone bar is full.
- Flick's own swipe handling rather than media_kit's `volumeGesture`/`brightnessGesture`, whose stock indicator can't match Afterglow. It reads raw pointer events, not a `VerticalDragGestureRecognizer`: media_kit's controls always enter their own vertical drag with the device's touch slop, smaller than Flick's 12 dp hysteresis, so a recognizer of ours would always lose the arena. Raw events also leave taps and double taps alone.
- Viewing history moved from Settings' Playback stop to App (user's choice, 2026-11-08). The swipe switch had to go in Playback, which then ran 58 px past 360x640 at normal text. History is the app's data, and App held only updates. On `main`, App is Android-only (the updater installs APKs), so on `main` App shows on every platform and only the update row is Android-only.
- `FocusFrame` creates its own semantics node, so `Semantics(selected:)` around it leaves the state on an unlabelled parent. The new tools merge them. `SpeedPanel` has the same structure and was left alone.

- 2026-11-14 · Download a season: the "Download quality" row was cut from Settings. It pushed "Check for updates" off the TV App panel, and the season sheet holds the same saved choice. Also cut (ponytail): the "next five episodes" choice, the size estimate, a ring on every episode row and a season progress page; see design/season-download.md section 3.
## Watched state and next episode (2026-11-08)

Spec: `design/watched.md`.
- Next episode is an ordinary history entry at position zero, not a new store: Continue Watching, Remove, the 100-entry limit and most-recent-first order come with it, and no timestamps are needed to tell which activity is latest.
- Moving on from the Up Next card counts as finishing, because an anime outro can start the card at 90% and the 95% rule left the old episode in Continue Watching. The bar's Next button doesn't count: that is a skip.
- Watch Now skips watched episodes and opens the title page when everything is seen, rather than replaying one. Cost: a rewatcher who finishes E1 isn't sent to E2 by Watch Now; autoplay and the row still are.
- Clear history now clears watched marks too, and stays reachable when only marks remain.
- Codex hit its usage limit before reviewing the spec or designing the rows. The user chose to let Claude design them this once (2026-11-07); Codex's spec review and visual review are still owed.


## Backup and restore (2026-11-08)

Spec: `design/backup.md`. From `morefeature.md`: My List, sources, history and settings were lost on uninstall.
- A typed key table, not "copy every key": a restored file is untrusted and `Settings` getters cast, so a wrong-typed value would throw at startup. Other branches' new keys can't be silently missed: `test/backup_test.dart` fails naming any unclassified literal key. Agreed with the coordinating session.
- Source links can hold private keys (raised by the coordinating session). The user chose "ask each time" over always including with a warning or always leaving them out. Leaving them out also strips them from the queue (`QueuedMovie.provider` is `addon.base`) and from addon-served posters; restoring such a file keeps this device's sources.
- Replace with Undo, not merge. No passphrase, no automatic backups, no TV fallback without a picker (public Downloads can't be read back after reinstall). Wi-Fi only stays out: it lives natively with the downloads.
- Codex was out of usage, so with the user's approval Claude designed the two sheets; Codex reviews them when it's back. From the renders: actions pinned under a scrolling list, and the consequence line moved above the counts, because on TV the counts ran past the fold and a remote can't scroll unfocusable text. Settings folded into that line rather than standing as a count-less row at the fold.
- Open with Flick (2026-11-07): every link from another app is confirmed in a sheet before anything connects; cut: always-open, `.torrent` URL download, `file:`. See design/open-links.md.

## Quiet control focus (2026-11-18)

- User direction overrides earlier app-wide ring guidance: white outlines remain only on movie/series cards and episode rows. Buttons, navigation, choices, streams and player/subtitle tools use quiet background feedback, including inside Title details.
- Focus ownership, activation, restoration, selection slashes, hover enlargement, reduced motion and error indicators remain. Skip and lock controls have no white perimeter. No preference switch.

## Quick Look ponytail gate (2026-11-26)

- cut: separate centred desktop panel and right-anchored TV panel → the kit's `showPlaybackSidebar` (draggable `showFlickSheet` on phone; 440 dp right sidebar on TV/desktop that slides in and out the same way and restores focus).
- cut: description "More" expander → 3 lines; the Title page (Details) has the full text.
- cut: 5-deep cap on the in-card history → an unbounded in-state stack (a list of previews, trivial memory).
- cut: Hero flight into the card → none. Posters already press to 0.97 and the sheet rises from the edge; a Hero over a sheet route fights the row scroll.
- cut: a new "Next in saga" caption on Continue Watching / Watch Again → deferred to improvements.md item 31 (it adds a third surface for the same data).
- kept: the Release/Story control, because the user asked for "the order" and the MCU's two orders differ from the first film.
- kept: the visible back arrow after an in-card swap, because Back must stay predictable inside a modal (`back-stack-integrity`).
- kept: the blur during the swap crossfade (phone/desktop only), as one `ImageFiltered`; it removes the double-image look of two posters crossfading.
- kept: lazy per-cell poster lookups, because bundled names make the strip usable offline and fetching 52 metas up front is waste.
- Codex spec review round 1 (REVISE, 10 points): all accepted. One settled differently: the scrim steps back through in-card history like Back (Flutter's barrier uses `maybePop`, which respects `PopScope`), while a drag-down closes the whole card. Stepping back re-centres the strip on that title instead of restoring the exact scroll offset and invoking cell.
- Phone container changed during the build: the kit's draggable sheet (via `showPlaybackSidebar`) opens at 65% height, which put Details at y 658 on a 360×640 phone in the failed-metadata state. Quick Look uses the content-sized `showFlickSheet` instead (up to 85%, drag-down still closes). Pinned by the "above the fold" tests in test/quick_look_test.dart, which fail with the draggable sheet.
