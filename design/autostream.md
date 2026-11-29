# Automatic streaming: brief + spec delta

Approved by the user on 2026-11-04. These rules win over `design/buffering.md` where they differ.

## 1. Brief delta (UX, Claude)

**Job:** press Watch Now and watch. Nobody should judge peers, releases or seeders. When a stream is poor, the app fixes it without asking.

**User decisions**
- Free sources only; no debrid, no scraper addons.
- Keep torrents. Warn once that peers can see the IP.
- Watch Now plays automatically. The title page keeps the source list (More Info).
- "Try another source" is gone. The player changes stream by itself.
- IntroDB supplies skip timestamps and Up Next's outro. **Superseded by `design/skip.md`:** a button by default, auto-skip opt-in, nothing announced.

**Screens (delta)**
1. Watch Now loading: the `BufferingPanel` Starting state over the background, while metadata resolves.
2. Player Starting state: the same panel while streams are chosen and raced. It replaces the torrent stage/peers page for addon playback. Stream-a-link magnets and downloads keep the stage page, because the user chooses a file there.
3. Torrent notice (new): one-time house sheet before the first torrent connects.
4. Player toast (new): short-lived message over the video. "Switched to 720p".
5. Settings: see `design/skip.md`.

**Flow map**
```
Discover hero ─ Watch Now ─► Loading ─► (first torrent ever: notice) ─► Starting panel ─► playing
                                │                  │ Cancel ─► back
                                │ no enabled stream source ─► Title page (shows Add a source)
                                │ metadata failed ─► inline error: Retry · More Info · Back
Title page ─ stream row ─► Starting panel (chosen stream first, same fallback)
playing ─ stalls / long buffering / open failure ─► next stream at same position ─► toast "Switched to 720p"
        └ nothing left ─► recovery overlay: Retry · Back
playing ─ reaches intro/recap ─► Skip button (`design/skip.md`)
playing ─ reaches outro (series) ─► Up Next card (Autoplay rules apply)
```

**State matrix**

| Surface | Loading | Error | Offline | Success |
|---|---|---|---|---|
| Watch Now | Starting panel with artwork | Inline message, Retry, More Info, Back | Same inline message, Retry | Fades into the player panel |
| Player start | Starting panel | Tries next stream, then recovery overlay | "Waiting for connection" | First frame |
| Mid-play | Buffering panel | Next stream, then recovery overlay | Waits and resumes; never switches | Toast |
| Notice | n/a | Save failure still lets playback continue; asks again next time | n/a | Continue / Cancel |
| Skipping | Lookup is silent | Any failure: no button, no message | Silent | Leaves the segment; nothing announced |

**Interaction notes**
- The toast never takes focus and never blocks touch. The player owns its 5 s lifetime and removal, counted from when there is a picture. It is announced through a live region.
- Back always leaves the player, including mid-race, and cancels the race.
- No screen here is allowed to scroll, except the notice sheet's overflow at large text in landscape.

**Applied**
- `ui-ux-pro-max`: loading feedback, 48 dp targets, no colour-only meaning, exit faster than enter.
- `apple-design`: Agency (Undo over confirmation, More Info as an escape), Responsibility (honest IP notice before the first connection), one purpose per surface, reduced motion as an opacity change.
- `emil-design-eng`: entry from offset and opacity never from zero, ease-out on entry, under 300 ms. The toast is passive playback feedback, so it still animates on TV.

## 2. Spec delta

### Stream choice (`lib/stream_pick.dart`, pure)
`rankStreams` drops external links and torrents with 0 known seeders, then orders by:
1. Direct links before torrents.
2. Group: suitable first, then low-seeder (< 15), then foreign-language-only, then over the limit.
3. Quality descending (over-limit streams: ascending, so the smallest overshoot comes first).
4. Torrents of the same quality: known size before unknown, then seeders per GB descending (user decision 2026-11-26: a small, well-seeded file starts and plays best; 2 GB/100 seeders beats 10 GB/300, 3 GB/400 beats 1.5 GB/20). Then seeders descending.

Quality order: 4K > 1080p > 720p > Unknown > 480p > 360p.

**Limit:** 1080p. 720p on metered networks, always, to protect the data allowance. Android TV may reach 4K only once a measured speed sustains it. When a speed estimate exists, a stream with known size and runtime must also satisfy `bytes/s × 1.25 ≤ speed`.

**Foreign-language-only:** the text carries flag emoji, none of them GB/US/JP, and no "multi"/"dual". Only applied when the audio preference is unset or English. This is a heuristic; More Info is the way around a bad pick.

**Speed estimate:** session peak torrent rate, blended with the saved value (up at once, down by a quarter), per Wi-Fi/metered. Saved in `Settings`.

**Link test at app start** (`lib/net_speed.dart`, 2026-11-26): 5 s after launch, on unmetered, online networks only, a streamed `GET speed.cloudflare.com/__down?bytes=25000000` is timed from its first chunk for at most 3 s (8 s connect timeout). The result is kept in memory for the session. Ranking uses `connectionSpeed`: the saved figure, the link test when nothing is saved, and the lower of the two when both exist. Metered networks never run the test and ignore it. Failures are silent.

### Starting and racing (`lib/stream_start.dart`)
`StreamStarter` owns the chosen stream for one video:
- A direct candidate wins immediately.
- Otherwise up to 3 torrents race for 20 s. The first with metadata, a peer and a playable file wins; the others are removed. Then the next 3, for at most 3 rounds.
- A chosen stream (row tap, Up Next) goes alone in round one. The ranked list loads only when needed.
- The starter asks for the notice before its first `add`.
- `play()` closes the starter after the route returns, so a next-episode `add` always follows the release.

### Automatic switching (player)
Pure rule `switchDue` in `lib/stall.dart`:
- Never offline or while a switch is running, and at most 3 per video.
- Due after 2 genuine stalls in 60 s (`PauseWait`), or 15 s of a stall, 30 s after a seek, 60 s while opening.
- Open failures switch immediately. A stall-driven switch never steps up in quality.

The opening and seek limits exceed the 15 s in the plan because recorded cold starts take 21 to 83 s and uncached seeks up to 20 s; 15 s would switch healthy streams, and each switch while opening restarts the wait for a first frame.

A stream that recovers while its replacement is being found stays, as does one committing to the next episode. A viewer who pauses during the race stays paused on the new stream. A slow-stream switch that finds nothing slower doesn't stop a dead stream from using higher qualities.

Three things mpv doesn't report had to be handled, all found on the emulator:
- **Frozen without buffering:** a seek on a starved torrent shows Pause at a frozen position and never reports buffering. `StuckWatch` treats playing with an unmoving position for 5 s as a stall.
- **Early end never idle:** media_kit runs mpv with `keep-open`, so a stream that dies pauses at `eof-reached` and never goes idle. The stop check now accepts either.
- **Last frame looks like progress:** the final frame reports about 63 ms after end of file, which cancelled the check. Only movement over 500 ms counts as recovery.

With nothing left to switch to, 90 s more of waiting shows the recovery overlay rather than Buffering forever.

### Skipping (`lib/skip.dart`)
`GET https://api.introdb.app/segments` (reads are public, attribution appreciated; terms at `introdb.app/docs/terms` permit media players). 5 s timeout, one lookup per video in memory, `429` waits for `reset_at`. Failure means no skipping.

`SkipTracker` rules: confidence ≥ 0.8, length ≥ 5 s, each segment once, a jump into a segment marks it as watched. Intros starting within 1 s become the start position when known before opening. Series outro: the earlier of T-30 s and outro start (ignored before 50% of duration or with `post_credits`). Movies never skip outros.

`Video` gains `imdb` for Kitsu titles (`imdb_id`, `imdbSeason`, `imdbEpisode`).

### Visuals (Codex)
`PlayerToast` and `showTorrentNotice`. Afterglow tokens only, `FlickTokens.stateDuration`/`artworkFadeDuration`, `FlickTv` type on TV, `FocusFrame` on TV, 48 dp targets, 360×640 and 960×540 at 1.3× text.

## 3. Ponytail

- cut: new Start route or loading page for addon playback → `PlayerScreen` shows its existing Starting panel from the tap.
- cut: passing candidate lists through every caller → `StreamStarter` looks them up lazily from `addons`.
- cut: peers/speed line → removed, the user asked for only the loading screen.
- cut: preemptive switching from download rate → stall triggers only; add if device tests show late switching.
- cut: step-up mid-video → next video re-picks.
- kept: racing, because a single dead torrent is the common slow start.
- kept: metered 720p cap beyond "starting", because a measured speed must not spend 4K-sized data allowance.

Not available: "next unwatched" for Watch Now. History only stores unfinished videos, so Watch Now opens the latest unfinished episode, otherwise the first.
