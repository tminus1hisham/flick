# Audio and subtitle preferences

Use the existing phone/TV track panels. A short inline explanation says selections are remembered for future videos; there is no additional settings screen or picker. Successful manual audio/subtitle selections persist normalized language codes in Settings. Subtitle Off is a distinct stored choice. Automatic selections never change preferences; failed track loads never save a choice. A storage failure leaves playback selected and shows an inline instruction to select again to retry saving.

The audio preference can also be `original` (Settings > Language > Audio language > Original): the track the release marks default, which is usually the original, else the first track. It is a value of the same preference, so the latest explicit choice wins: a manual pick in the track panel replaces it with that language, and choosing Original again in Settings restores it. Any audio preference other than English also turns off the English-first release ordering in `stream_start.dart`.

**Stereo audio** (`stereoAudio`, Settings > Language) sets mpv's `audio-channels` to `stereo` instead of its default `auto-safe` when each player opens, for boxes that play surround video without sound. It applies from the next video; Retry keeps the open player's value. Live multiview's tile players don't read it yet.

Subsequent videos match fresh tracks by language, preserving existing engine fallback when no match exists. Explicit subtitle language overrides the device/audio heuristic and an engine-selected subtitle. With no preference the device-language heuristic remains. Stream-provided subtitle files precede addon files, then embedded tracks; embedded-only offline playback needs no network result. Subtitle files retain the existing isolated HTTP transport without video headers.

A caption explicitly saved for a download is selected locally before these language defaults, including captions without language metadata. Global Off and a current manual choice still win. Saved captions suppress automatic subtitle-server requests; Find online subtitles is explicit. See `offline-subtitles.md` for persistence and cleanup.

Retry reapplies the current video's selected track/file or Off before considering saved preferences. This also preserves a commentary track or a track with unknown language within the current video. Unknown-language tracks are never persisted as a language preference; the panel explains that limit. Reopening resets automatic-selection flags, and a generation guard discards subtitle operations from the previous open.

Persistence and pure selection tests in test/player_tracks_test.dart cover reload, aliases, new track IDs, independent audio/subtitle values, Off/re-enable, missing-language fallback, explicit overrides, source precedence, offline embedded tracks and Retry. Native track switching, restart/offline playback, real subtitle failures and physical phone/TV accessibility remain acceptance work.
