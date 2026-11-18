# Completion, Rewatch and Restart

The cinematic takeover and metadata-ranked mixed recommendations in [completion-redesign.md](completion-redesign.md), approved 2026-11-18, supersede this document's completion-sheet presentation and two-catalog/three-pick discovery policy. The replay, restart, verified viewing orders and playback precedence below still apply.

Approved 2026-11-18. Reuse Afterglow and the existing playback handoff; no new dependencies or services.

1. Persist a scoped restart cursor in viewing history, keeping watched marks. Commit only on successful playback, follow immediate released episodes, and include cursors in backup/clear history.
2. Add Rewatch and the two-choice Restart sheet to Title and completion. Reuse season/episode controls; explicit replay starts at zero.
3. Bundle exact-ID franchise viewing orders (separate continuities, explicit crossover links). Load metadata and at most two genre catalogs near completion; never warm streams for suggestions.
4. Show a single completion panel only after confirmed completion, behind episode Up Next and explicit movie queues. Play selected suggestions through the shared handoff; support identified downloads and offline replay.
5. Verify history/backup, ordering/suggestions, completion/failure/precedence, navigation, normal/enlarged phone/TV/desktop layouts; run analysis, tests, design gates and builds. Hardware acceptance remains separate.

Completion content may scroll at small sizes or enlarged text. Replay/Back remain reachable; use kit sheets, token colours, 48dp focusable targets, labelled artwork and reduced-motion transitions.

Approach: bundled orders give deterministic key-free coverage; TMDB and universal chronology are deliberately excluded. Preserve immediate watched successors. Genre suggestions are bounded catalog discovery, not personalized inference.

## Viewing-order sources

Checked 2026-11-18. The ordering is editorial release order within the listed continuity, not an official universal chronology. Alternate cuts and cross-continuity jumps are excluded.

- Transformers: [Paramount's released-film overview](https://www.paramountplus.com/sneak-peak/where-to-watch-transformers-movies/) and [The Last Knight](https://www.paramountpictures.com/movies/transformers-the-last-knight). Bay's five films and Bumblebee/Rise of the Beasts are separate orders; animated Transformers One is excluded.
- Tobey Maguire: Sony's [Spider-Man](https://www.sonypictures.com/movies/spiderman), [Spider-Man 2](https://www.sonypictures.com/movies/spiderman2), [Spider-Man 3](https://www.sonypictures.com/movies/spiderman3).
- Andrew Garfield: Sony's [The Amazing Spider-Man](https://www.sonypictures.com/movies/theamazingspiderman) and its named sequel (2014).
- Tom Holland: Sony's [Far From Home](https://www.sonypictures.com/movies/spidermanfarfromhome), [No Way Home](https://www.sonypictures.com/movies/spidermannowayhome), [Brand New Day](https://spidermanbrandnewday.movie/home/); [IMDb identity/release](https://www.imdb.com/title/tt22084616/releaseinfo/) confirms the released 2026 entry. Avengers crossovers are outside this first Spider-Man order.
- DC: [Wonder Woman](https://www.dc.com/movies/wonder-woman-2017) to [theatrical Justice League](https://www.dc.com/movies/justice-league-2017). The preceding Man of Steel/Batman v Superman links form a character viewing path, not every DC release.
- Registry IDs are canonical IMDb IDs. Direct IMDb fetches were blocked (403); indexed IMDb title results and publisher identities were used. Do not infer IDs from names at runtime.
- All 20 registry identities also resolved to the expected movie names/years through the app's real Cinemeta endpoint; captured in `build/completion-identities.json`.

## Offline and state behavior

Completion uses confirmed EOF, not the watched threshold. Existing episode Up Next and the explicit movie queue take precedence. Restart uses saved episodes when full metadata cannot load, labels that limitation, and disables beginning unless S1 E1 is known. Online metadata expands that list when available. Partial metadata is carried through playback handoffs so a saved subset is never presented as the full series.

Applied: UI/UX Pro Max — labelled controls, state coverage and 48dp targets; Apple design — predictable dismissible sheets and reduced motion; Emil design engineering — reuse the task panel and preserve focus while asynchronous results arrive.

## Verification

- The 28 focused regressions pass (`build/completion-feature-final.log`): cursor persistence/rollback/scoping, backup/clear, watched successors and continuity boundaries, bounded genre requests, EOF versus early stop/95%, queue/episode priority, caught-up wording, selected-title retry/handoff, late results, local file reuse and in-player episode selection, empty episode metadata, normal/enlarged layouts.
- Real-font/icon exports cover phone, Windows and TV at 1.0/1.3 text: 24 renders (`build/completion-visual/`, `build/completion-renders.log`). Reviewed suggestion hierarchy, pinned replay/Back, the two restart choices and episode picker. Content may scroll; actions remain outside that scroll. Fixtures use missing-artwork fallbacks, not real-provider poster acceptance.
- Independent review was limited to supplied source excerpts because the reviewer lacked filesystem/image tools. It found no definite defect; it is not independent visual acceptance.
- Full-suite, final analysis, native build and Kotlin gate results are recorded in the work-history entry after completion. Verification input hashes are in `build/completion-input-hashes.json`.
- Not exercised on physical devices: provider EOF/handoff, native seek-to-zero, phone media_kit fullscreen, physical remotes, TalkBack/screen readers and offline provider recovery. No installation was performed. Replay actions explicitly target the current device; extending the companion protocol with restart-run semantics is outside this change.
