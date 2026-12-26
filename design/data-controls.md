# Mobile data controls: brief and spec delta

Follows `design/RULES.md`. Uses the existing Afterglow tokens and kit: no new direction, preset or package.

## Users and jobs

- A viewer on paid mobile data wants to know before a film starts spending it. A film can use gigabytes.
- A viewer whose Wi-Fi drops mid-film wants to find out, not discover it on the bill. Today playback carries on over LTE in silence (seen on the phone on 2026-11-05, as a "live Wi-Fi to LTE handoff that kept playing").
- A viewer watching torrents on mobile data doesn't want to pay to upload to strangers.
- A viewer wants to see roughly how much mobile data has gone.

## What exists today

- `networkMetered()` (native `metered`) is true when the active network lacks `NOT_METERED`. False when it can't tell.
- `rankStreams` ranks anything above 720p last on metered, but still plays it when nothing else is left. So it is a preference, not a limit.
- Downloads have their own Wi-Fi-only switch, which this leaves alone.
- libtorrent runs with no upload limit on any network.
- A streaming torrent downloads its whole file as fast as peers allow, whatever the player is doing: `want()` in `Torrents.kt` gives every piece of the file `Priority.DEFAULT`, and deadlines only reorder them. So pausing mpv doesn't stop a torrent spending, and watching 10 minutes of a film on LTE can fetch all of it.

## The setting

**On mobile data**, a row in Settings' App stop, inside the Maximum quality fold-out (Playback and App must both fit 360×640; placement to confirm), using the existing `_link` and `_choose` sheet. Persisted as `Settings.meteredPlayback`; a bad saved value reads as the default. A failed save keeps the old value and shows the existing inline failure with Retry.

| Choice | Starting playback on metered | Wi-Fi drops during playback |
|---|---|---|
| **Ask first** (default, to confirm) | Sheet once. Continue covers everything until Flick next sees an unmetered network | Pause, then the sheet, unless already answered |
| **720p or lower** | No sheet. Automatic choice never goes above 720p | Keeps playing; automatic switches and the next episode stay within 720p |
| **Don't stream** | Sheet saying it's off, with a one-video override | Pause, then the sheet |

"Metered" includes a Wi-Fi network flagged as metered. The copy says "mobile data" because that's the word people use, and this is paid data either way.

An explicit tap on a release still wins over 720p or lower, as an explicit choice does everywhere else in Flick. If nothing automatic fits within 720p, the same sheet asks rather than failing: "No 720p version. Play the next size up?"

## Flow

Every online start passes one gate, `allowStreaming(context, {size})`, before the player opens:

| Route | Where the gate goes |
|---|---|
| Addon, Moviepire, Anime, queue, Watch Now | `play()`, once per pass of its loop, so the next episode is covered |
| Live | `playLive()` |
| Live multiview | Before pushing `LiveMultiviewScreen`, in `lib/screens/live.dart` |
| Stream a link | `TorrentScreen._start`, when it isn't a download |
| Offline files, downloads | Not gated: no streaming |

Declining leaves the viewer where they were. Watch Now's existing path handles this: `play()` returns and the page pops. Offline and "can't tell" never ask.

During playback, `DataHandoff` (in `lib/data_saver.dart`) checks `networkMetered()` every 5 s while a player streams, and only reacts to the change from unmetered to metered. Seeing unmetered clears Ask first's answer. It is hooked from `PlayerScreen` in as few lines as possible: construct, dispose. **Multiview has no handoff guard in this round** (see Cuts).

Pausing has to stop the spending, not only the picture. On a handoff pause the player's torrent is held too, and released by Keep watching or by play, because otherwise libtorrent keeps fetching the file. This needs a new native `holdStream(id, on)` calling `th.pause()`/`th.resume()`: the existing `TorrentEngine.pause` doesn't reach `th.pause()` for a torrent that is only streaming, because `applyDownloadNetwork` returns early unless it is a download. A direct or HLS stream stops once mpv's demuxer cache is full, so up to 128 MiB more can arrive; the copy says "paused", and never that nothing more will be used. Up Next can't fire during this: its countdown needs `playing`.

## The sheet

Reuse `_TorrentNotice`'s layout rather than building a second one: extract it as `NoticeSheet(title, body, primary, secondary)` in `lib/screens/torrent_notice.dart`, and have both use it. So there is no new visual language, and the existing slash heading, 48 dp buttons, TV focus and landscape side-by-side all carry over. In the player it opens through `_sheet`, so it works inside media_kit's fullscreen route.

| Case | Heading | Body | Primary | Secondary |
|---|---|---|---|---|
| Ask, starting | You're on mobile data | This video is 1.4 GB. / Streaming can use several GB. | Continue | Not now |
| Don't stream, starting | Streaming is off on mobile data | You can change this in Settings. | Not now | Play this one |
| Over the limit | No 720p version | The smallest one is 1080p, 2.1 GB. / The smallest one is 1080p. | Not now | Play it |
| Handoff | Wi-Fi dropped | Playback is paused. Carrying on uses mobile data. | Stay paused | Keep watching |

The size appears only when the addon reports it (`describe(stream).size`); nothing is estimated. Primary always means spending nothing, except when the viewer is starting something under Ask first, where Continue is what they came to do. TV autofocuses the primary. Back or a scrim tap always means don't spend: it declines a start and stays paused on a handoff.

## Torrent upload

On metered, session `upload_rate_limit` drops to 1 KiB/s; on unmetered it returns to 0, which in libtorrent means unlimited, so a limit of 0 must never be used to mean "none". It applies at session start and in the existing `networkChanged` callback, on `ctl`. No setting: nobody wants to pay to upload.

It can't be exactly zero: peers still exchange protocol messages. Torrents may also download more slowly on metered, because peers favour peers that upload. This is measured on the phone, not assumed.

## Torrent read-ahead (to confirm)

On metered, stop fetching a streaming torrent further than a window ahead of the player, so a viewer pays for what they watch rather than the whole film. In `Entry.reschedule()`, pieces outside the window get `Priority.IGNORE`, and move back as the reader advances; on unmetered, or when the file is also a download, today's behaviour stays. The window reuses the bitrate-aware `window()` in `Http.kt`. It needs careful device testing with seeks, because it changes how every metered torrent plays, and no test here can show it working.

## The counter

**Mobile data this session** in the Playback stop, under the setting. "About 312 MB, all apps", "None yet". Hidden when Android reports the counter as unsupported (-1), which also covers devices with no modem.

Source: `TrafficStats.getMobileRxBytes() + getMobileTxBytes()` minus a snapshot taken when the native plugin attaches. A session is one run of Flick's process.

Why not the obvious per-app counters:

- `TrafficStats.getUidRxBytes` totals all interfaces. AOSP's `bpf_traffic_account` (`netd.c`, Android 11) has no loopback exclusion, so bytes passing from the local torrent server and the FCTV proxy to mpv could be counted again.
- `NetworkStatsManager.queryDetailsForUid` reads this app's mobile traffic with no permission and excludes loopback, but Android documents its buckets as hours long, "cannot be used to measure data usage on a fine grained time scale".

So the label says "all apps", because that is what it measures. A metered Wi-Fi hotspot isn't counted. The row refreshes every 5 s while it is on screen, and a counter that goes backwards reads as no change.

## State matrix

| Piece | Loading | Empty | Error | Offline | Success |
|---|---|---|---|---|---|
| Setting row | None: local | Default | Save failure: inline Retry, old value kept | Works | Current choice |
| Gate sheet | None: asks before any request | n/a | `networkMetered` failure reads as unmetered | Not shown; existing "Waiting for connection" applies | Player opens |
| Handoff | None | n/a | Check failure: nothing happens | Not shown: offline isn't metered | Pause and sheet |
| Over-limit sheet | Player's loading panel | Nothing to play: existing recovery overlay | Declined: existing `declined` path, same as the torrent notice | n/a | Player continues |
| Upload limit | None | n/a | Logged; torrents carry on | n/a | Not visible |
| Counter | "None yet" | "None yet" | Hidden when unsupported | Keeps its last value | Value |

## Interaction, motion and accessibility

- `selectionClick` on a setting change; no haptic on the gate (`mediumImpact` on the handoff pause, because it interrupted something the viewer didn't touch).
- Sheet motion comes from `showFlickSheet`, which honours reduced motion. No new durations.
- 48 dp targets and no clipping at 1.3× text, from the existing notice layout. Headings are `Semantics(header: true)`. The handoff sheet's heading announces, since the viewer may not be looking. Figures use `monoStyle` where they sit in a row.
- The counter's text is a whole phrase for TalkBack: "Mobile data this session, about 312 megabytes, all apps". It isn't a live region: it changes constantly and nobody is waiting for it.
- TV: the same rows through `_link` and the same sheets through `TvActionButton`. TVs are rarely metered, and a metered hotspot behaves the same.

**Allowed to scroll:** the Playback stop already does. The sheet fits a 360×640 phone without scrolling at 1.0×; its `SingleChildScrollView` is for 1.3× text in landscape.

## Files

| File | Change |
|---|---|
| `lib/data_saver.dart` (new) | `MeteredPlayback`, the pure gate decision, `DataHandoff` with an injected check and clock, the session's Ask answer, number formatting for the counter |
| `lib/state.dart` | `meteredPlayback` and its save, away from `skipSegments`/`autoSkip` |
| `lib/stream_start.dart` | Hard limit in `_lookup`'s result when the mode is 720p or lower on metered; `confirmOverLimit` hook beside `confirmTorrents`, set in `play()` so `player.dart` isn't touched |
| `lib/playback.dart`, `lib/screens/live.dart`, `lib/screens/torrent.dart` | One gate call each |
| `lib/screens/torrent_notice.dart` | Extract `NoticeSheet`; the gate's sheets |
| `lib/screens/settings.dart` | The two rows |
| `lib/screens/player.dart` | The `DataHandoff` hook only |
| `android/.../Torrents.kt` | `torrentUploadLimit(metered)`, its application, the `mobileData` method |
| Tests | `test/data_saver_test.dart`, Kotlin `TorrentsTest` addition, `test/settings_dial_test.dart` additions if rows move |

## Cuts (ponytail)

- cut: a data budget or warning at N GB → the counter. Add it if viewers ask.
- cut: a per-title or per-network memory of the answer → until Flick next sees an unmetered network.
- cut: the counter in the player tools sheet → Settings. The sheet is on an unmerged branch, and every row there costs a `player.dart` edit. Add it once `player-tools` lands.
- cut: a handoff guard in multiview → the entry gate only. Multiview owns separate players; it needs its own pause. It's the heaviest data user, so this is the first follow-up if the feature lands well.
- cut: reducing quality in place on handoff under 720p or lower → the next automatic switch honours the limit. Swapping streams mid-film could rebuffer on the worst possible network.
- cut: a per-app counter → all-apps, labelled. See The counter.
- cut: a Mobile data screen of its own → two rows in Playback.
- kept: three choices, because they were asked for, and Don't stream behaves differently where it matters: it offers the safe answer first.
- kept: a one-video override under Don't stream, because a person who has decided to spend data shouldn't have to go to Settings and back.

## Applied

- **ui-ux-pro-max:** `error-recovery`, `confirmation-dialogs`, `undo-support` (override), `contextual-live-badge-updates` (counter is not a live region), `number-tabular`, `touch-target-size`, `progressive-disclosure`, `color-not-only`, `primary-action`, `modal-escape`.
- **apple-design:** Responsibility and Agency (a warning before a cost, and the choice stays with the viewer; a confirmation only where the cost is real and hard to undo); Simplicity (two rows, one sheet); feedback as status versus warning; utility rule for haptics (only the pause the viewer didn't cause).
- **emil-design-eng:** frequency decides motion (a sheet seen rarely may animate; the counter never does); good defaults over options; edge cases handled invisibly (the answer clears on Wi-Fi, a counter going backwards reads as no change).

## Not verifiable here

No phone or TV is attached. `PlayerScreen` can't be pumped, so the `DataHandoff` hook has no widget test; `DataHandoff` itself is tested with fakes. To check on a device, with the user's say on paid data:

- `upload_rate_limit` takes effect, and what it does to torrent download speed on LTE.
- A handoff pause really stops the torrent's traffic, and Keep watching picks it up again.
- Read-ahead, if built: playback, far seeks and stall recovery on LTE, and the data one short watch uses.
- The counter against Android's own Data usage screen, over one film.
- The handoff from Wi-Fi to LTE, inline and in media_kit's fullscreen route.
- Whether `getMobileRxBytes` works on the Redmi (`-1` hides the row).
