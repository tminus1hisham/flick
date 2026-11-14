# Download a season: brief and spec (delta)

User request (2026-11-13): streamline downloading. Chosen: **automatic**. Flick picks the release for each episode itself, as Watch Now does, and prefers one season-pack torrent. Branch `season-download`, worktree `../stremio-season`. Reuses the Afterglow direction, tokens and kit; no new package.

## 1. Brief (UX, Claude)

### Users and jobs
One person on a phone or a TV, on home Wi-Fi, before travel or a weekend. Job: "keep this season on the device" without opening ten stream lists.

### Flow
```
Title (series) · Episodes pane
  season chips  S1 S2 S3
  season action  ⤓ Download season 2                (one row, under the chips)
        └─ tap ─► kit sheet "Download season 2"
                    10 episodes · 2 already downloaded are skipped
                    Quality   Smallest | Balanced | Best      (remembered; same value as Settings)
                    [ Download 8 episodes ]   Cancel
        └─ confirm ─► sheet closes; focus lands on the season action, which now reads:
                    "Finding releases · 3 of 8"          action: Stop
                    "Waiting for connection"             action: Stop
                    ─► "8 queued"                        action: Downloads (opens the tab)
                    ─► "6 queued · 2 couldn't be added"  action: Try again (only those two)
                    ─► "3 queued · stopped"              action: Continue (the rest)
                    ─► "Storage full · 3 queued"         action: Downloads
Confirming starts a search, not ten downloads at once: episodes are queued as their releases are found.
The search runs while the Title page exists, also under the player or another page. Closing the Title page
stops it; the sheet says so. What is already queued keeps downloading.
One season at a time: while season 2 is being searched, another season's action reads "Finishing season 2" and is off.
Settings · Playback: "Download quality" row (Smallest / Balanced / Best), beside Maximum quality.
```

### Screen inventory (delta)
1. **Season action** on the Title page's Episodes pane, phone and TV: a status text and exactly one action, in six states (idle, searching, waiting, done, partly done, stopped or storage full). On TV it is one focus stop between the chips and the first episode; Select does the state's one action.
2. **Season sheet** (`showFlickSheet`): count line ("10 episodes · 2 already here or downloading"), quality choice, the line "Closing this page stops the search", one primary action counting the eligible episodes. Content-sized at 360×640; it may scroll above 1.3× text.
3. **Settings row** "Download quality", through the existing choice sheet (`_choose` in `lib/screens/settings.dart`).

No new screen. Downloads, its rows, storage line and policies are unchanged.

### State matrix
| Piece | Loading | Empty | Error | Offline | Success |
|---|---|---|---|---|---|
| Season action | "Finding releases · n of m" with a determinate track (kit `progress.dart`) and Stop | hidden when the season has no episodes or no automatic source is on. Every episode downloaded: "Season downloaded" with a check and no action. Every episode downloaded or downloading: "Season downloading", action Downloads | "n queued · k couldn't be added", action Try again; none queued: "Couldn't add this season", action Try again; device storage full: the run ends with "Storage full · n queued", action Downloads | "Waiting for connection" replaces the count; the search resumes when the network returns, nothing is marked not found while offline | "n queued · Downloads" |
| Season sheet | none (opens instantly from data already on the page) | primary action disabled with "Every episode is already downloaded" | a failed quality save keeps the old value and says so inline | same as online; the action still queues, and the existing Wi-Fi-only rule holds the transfers | closes on confirm |
| Settings row | n/a | n/a | existing inline save failure | n/a | value shown on the row |

### Interaction notes
- **Sheet, not dialog or inline:** the action commits several gigabytes, so it gets one confirming step with the number of episodes on the button. Nothing else asks for confirmation.
- **Haptics:** one light impact on confirm. The downloader's own per-download impact is suppressed during a run, and nothing fires at the end.
- **Motion:** the action's states cross-fade in place (`FlickTokens.stateDuration`, `curveIn`/`curveOut`), no size change between states: the row reserves a stable area (status text over the track, the action trailing; at least 56 dp, the action at least 48 dp) and wraps the status to two lines at large text rather than truncating. Reduced motion: instant swap. The sheet uses the kit's own motion.
- **Accessibility:** each state's action has a full label ("Download season 2, 8 episodes", "Stop finding releases", "Try again, 2 episodes", "Open Downloads"); progress is announced politely at start, at the end and on failure, not per episode. 48 dp target. TV: Select opens the sheet; Back closes it and focus returns to the action.
- **Scrolling:** the Episodes pane already scrolls (a list); the action adds one 48 dp row. The sheet does not scroll.

### What the app decides for the user
- **Release per episode:** enabled automatic sources only (never Moviepire). `rankStreams` with the download quality as the cap. A torrent already chosen for an earlier episode of this run wins when the answers for this episode offer it too. That makes a season pack likely, not certain: packs are not searched for ahead of single episodes. Up to three candidates per episode, then the episode is counted as "couldn't be added" (a source error, a details timeout and a refused download all land there; the reason is kept for the log, not shown).
- **Quality:** shown as "Smallest · up to 480p", "Balanced · up to 720p" (default), "Best · up to 1080p". Never 4K. A release above the cap, or with no readable resolution, is not a candidate. The value is read once when a run starts. Independent of Maximum quality, which governs playback.
- **The right file:** two rules, in this order. (1) A stream with a `fileIdx` came from the source's answer for this one episode, so the index is trusted as Stremio trusts it, provided the file exists and is a video and `guessFile` does not surely name a different file; a sure contradiction rejects the candidate. (2) A stream with no `fileIdx` needs a sure guess (a unique SxxEyy match, or the only video). An unsure guess is a failed candidate: no episode is better than the wrong one.
- **Eligible episodes:** not downloaded and not downloading, checked again at confirm and before each episode; specials only when the Specials chip is the selected season.
- **Off Android** (`device.torrentDownloads` false): direct links only.

## 2. Spec (delta)

### Logic: `lib/season_download.dart` (new, no widgets)
- `enum DownloadQuality { smallest, balanced, best }` with `cap` (`'480p'`, `'720p'`, `'1080p'`) and `label`; saved in `Settings` as `downloadQuality` (default balanced).
- `class SeasonDownload extends ChangeNotifier`: `SeasonDownload(meta, episodes, {engine, lookup, now})`; `run()`, `stop()`, `retry()`; fields `total`, `done`, `queued`, `missing` (videos), `waiting` (offline), `running`.
- Per episode, in order, one at a time:
  1. `addons.streams` for every `autoSources` source (failures ignored), then `rankStreams(..., maxQuality: cap, metered: false, tv: false)`.
  2. Candidates: the run's pack torrent first when present in the answers (same info-hash), then the ranked list; at most three.
  3. Direct link: `downloads.enqueueStream`. Torrent: `engine.add(magnet, dir, downloadOnly: true)`, wait for metadata (30 s), `guessFile` for the episode; a sure guess or the stream's `fileIdx` goes to `downloads.start`; anything else is a failed candidate. A torrent that queued becomes the run's pack torrent.
  4. `networkOnline()` is checked before each lookup and again after any failed lookup or failed candidate. When it answers false the episode is kept, `waiting` is set, and the same episode starts again from step 1 once the network is back, with its three candidates intact. Nothing is counted as failed while offline.
- `stop()` ends the loop after the current step; nothing already queued is removed. A torrent added for a candidate that was then rejected, or that was mid-details at `stop()`, is removed with `remove(id, unlessKept: true)` unless a queued download uses it.
- A storage failure from the downloader (`remainingBytes` short, or the engine's storage error) ends the run in the storage-full state; later episodes are not tried. That state's action opens Downloads, where space is freed. When the Title page is shown again the row reads "n queued · stopped" with Continue, which runs the episodes still eligible; if space is still short it ends in storage full again.
- Results carry their season; a run for one season never updates another season's row.
- The native side must keep earlier files wanted when another file of the same torrent is registered (`download` in `Torrents.kt` sets every other file to IGNORE today). That change ships with a Kotlin unit test.

### UI
- `lib/screens/season_action.dart`: `SeasonAction` (the status-and-action row) and `showSeasonSheet`. Visual layer by Codex from the tokens in `lib/theme.dart`; pieces to reuse: `showFlickSheet` (`lib/kit/sheet.dart`), the download track (`lib/kit/progress.dart`), `TvActionButton` and `FocusFrame` (`lib/kit/focus.dart`), `DownloadButton`'s glyphs.
- `lib/screens/title.dart`: one sliver between the chips and the episode list, keyed, shown for the selected season; `SeasonDownload` lives in the Title state and is stopped in `dispose`.
- `lib/screens/settings.dart`: `_downloadQualityRow()` after `_qualityRow()`, same `_slot`/`_link`/`_choose` pattern.

### Tests
- `test/season_download_test.dart`: season pack reused; three candidates then not added; direct link; skip of downloaded and downloading episodes; stop (also during details, leaving no stray torrent); continue and retry only what is left; offline waits and counts nothing failed, including a connection lost during a request; quality cap and unknown resolution; a conflicting `fileIdx`, an unsure guess, specials and a file holding two episodes; storage full; a second confirm while running does nothing.
- `test/season_action_test.dart`: all six states at 360×640 and 1.3× text, phone and TV; semantics labels; sheet counts; focus on the action after confirm and after Back; another season's action off during a run; leaving and returning to the page; reduced motion.
- Settings row test beside the Maximum quality ones.
- Each fix with a negative gate (the pack reuse, the offline rule, the Kotlin file priorities).

## 3. Ponytail

Ultra, on the UX:
- cut: "next five episodes" choice → the whole selected season only; one choice less in the sheet, and Smart downloads (backlog item 29) is the right home for "keep the next ones".
- cut: size estimate in the sheet → sizes are unknown before the lookups; Downloads already shows each size and the free space.
- cut: a ring on every episode row → the season action's status line and the Downloads tab; ten rings add ten listeners for one fact.
- cut: a separate "Season downloads" screen or progress page → the status line in place.
- cut: per-episode haptics and announcements → one at the end.
- kept: the confirming sheet, because one tap otherwise commits many gigabytes with no way to see how many episodes.
- kept: the quality choice inside the sheet as well as in Settings, because this is the moment the size matters; it is the same saved value, not a second setting.

Full, on the UI and code plan:
- cut: a new headless "torrent resolver" class → the engine calls `StreamStarter` and `TorrentScreen` already make (`add`, `status`, `files`, `guessFile`), in one loop.
- cut: a new progress widget → `lib/kit/progress.dart`.
- cut: a new sheet scaffold → `showFlickSheet`.
- kept: `SeasonDownload` as its own file, because the Title state is already 1,300 lines and the loop needs tests without a widget.
- no new dependency.

## Applied
- ui-ux-pro-max: `primary-action` (one per sheet), `touch-target-size`, `progressive-disclosure` (quality in the sheet, default chosen), `confirmation-dialogs` scaled to a bulk action, `error-recovery` (Try again retries only what is missing), `loading-states` (determinate count), `offline-support`, `toast-accessibility`/polite announcements, `layout-shift-avoid` (one row height in all states), `dynamic-type` (1.3×).
- apple-design: Agency (confirm with the real number, Stop always available), Simplicity not minimalism (the count on the button), feedback kinds (status, completion, error), spatial consistency (states change in place; focus returns to the trigger), reduced motion as a cross-fade or instant swap.
- emil-design-eng: animate only what is seen occasionally (state swap, not per-episode ticks); ease-out on enter; under 300 ms; press scale 0.97 on the action; no animation from scale 0; asymmetric exit.
