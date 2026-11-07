# Live multiview

Approved 2026-11-04: enter through Live → Multiview, choose at least two games, then Watch. Phone capacity is two; non-TV windows with a shortest side of at least 600 logical pixels allow four; Android TV allows six. Selection stays in memory and does not change the saved Live queue.

The picker reuses Live's sport filters, search, empty/error/refresh states and event rows. Selected games have a check and selected semantics. At capacity, deselect a game before selecting another. Add uses the same picker and ignores games already playing. Removing the last tile returns to selection. Back closes the most recently opened server panel before leaving multiview.

The playing surface uses keyed, positioned tiles under one stable Stack. Rotation rearranges existing video elements without reopening streams. Two streams stack in portrait; wider views use two columns for up to four and three for five/six. Portrait reverses the grid dimensions. Aspect ratios are preserved. On capacity reduction retain the selected audio tile, then earliest added games, releasing excess resources and announcing the change.

Each tile starts its first available server and owns loading, buffering, error/Retry, server selection, pause/resume, return to live and removal. Other tiles continue when one fails. Controls retain 48dp targets, labels, the house remote focus ring and horizontal reveal where necessary. Event/server labels use two lines; error details may scroll within a tile. No new motion is added; sport loading follows reduced-motion preferences.

Server selection covers only its owning tile with a scrollable list and Close action. Its video stays mounted underneath; the other tiles stay visible and interactive. The covered tile's controls are excluded from touch, focus and accessibility until dismissal. Close, Back and choosing a server restore the Servers button's focus after the panel disappears. Local route history handles Back and is removed if resizing removes that tile.

Audio belongs to the activated tile, never the merely focused tile. Every other player is muted before the selected player is unmuted. Removal/disposal joins this audio queue to avoid overlapping sound. Backgrounding pauses all tiles; returning resumes those previously playing, preserving deliberate pauses. PiP, recording, saved layouts, and movie multiview are excluded.

`LiveClient(session: id)` adds optional `session` arguments to the existing native operations. Calls without an identifier retain the default slot. The native registry bounds all active slots to six and gives each slot its own staged/committed media and cancellation generation. Identity checks prevent removed slots from publishing late preflight results, even if their name is reused. Stop and cancel are handled before queued provider work; activity destruction closes every slot. Existing bounded request/header/redirect validation and proxy limits remain in force.

Each tile owns a media_kit player with a 64 MiB buffer configuration. Multiview owns one existing download-priority lease until its last stream closes or the route exits. Native player construction is behind a small injectable interface so layout and lifecycle tests do not require libmpv.

Applied guidance: ui-ux-pro-max — labelled controls, keyboard access, selected semantics and minimum targets; apple-design — immediate selection feedback and stable spatial placement; emil-design-eng — retain players/focus across layout changes and reuse existing controls. The existing Afterglow direction and user-approved implementation plan supply the visual specification.

## Acceptance

Automated coverage belongs in `test/multiview_test.dart` and `LiveMediaSessionTest.kt`: caps/layouts, duplicate prevention, audio ordering, tile-local failures, fresh Retry/server selection, late resolution rejection, resize retention, background pause intent, native slot limits/cleanup and default bridge compatibility. Widget coverage uses fake players at phone/tablet/TV sizes with 1.3× text, rotation, selection/removal and remote activation.

Physical decoding, simultaneous audio isolation, network recovery, memory, repeated add/remove, TalkBack, remote reveal/focus and download-priority behavior still require device acceptance. An emulator without working video rendering does not establish that acceptance. Measure two, four and six streams on the corresponding hardware; screen capacity is not a decoder or bandwidth guarantee.
