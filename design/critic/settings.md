# Critic and review: Settings, The Dial

Spec: `design/settings.md`. Commit reviewed: `006cc47`. Evidence: widget-test renders in `build/settings-dial/`, plus the critic's own captures. No video exists and nothing has run on a device, so motion was judged from code and one probe.

## Verdicts

| Review | Round | Verdict | Scores |
|---|---|---|---|
| QA critic | 1, on `006cc47` | **FAIL, and it stands: no second round has run** | distinct 8, hierarchy 8, motion 5, craft 7, states 5, theme 8, a11y 5, space 8 |
| Code review | 1, on `006cc47` | FAIL | Merge-ready after review items 1, 2, 3 and a real assertion for item 1 |

The rubric caps forced three scores: motion for hard-cut state changes, states for missing states, a11y for clipped text at 1.3×. The user asked for the merge on 2026-11-06 with the critic's FAIL standing and critic findings still open.

## Code review findings

| # | Severity | Finding | Status |
|---|---|---|---|
| 1 | High | TV: Up from a panel's first row could land on the wrong tab and change stop | Fixed `f61295c`, all four stops tested |
| 2 | Medium | TV: focus jumped when a failure cleared, so the next OK changed the wrong setting | Fixed `1ae7063` |
| 3 | Medium | A repeated failure wasn't announced again, and the announcement omitted Retry | Fixed `1ae7063` |
| 4 | Low | TV: Left from the stepper's `−` moved to another row | Fixed `f61295c` |
| 5 | Low | Going flat mid-drag stranded the panels between stops | Fixed `f61295c` |
| 6 | Low | A row briefly shows the attempted value during a write | Spec corrected: writes take milliseconds |
| 7 | Low | Dial labels had no large-text handling | Fixed `f61295c`: flat tabs above 1.6× |
| 8 | Nit | TV tab strip always scrolled by 20 dp | Fixed `f61295c` |
| 9 | Nit | Auto-skip indent is 20 dp, the spec says 12 | Fixed `3ec648f` |
| Tests | | Two tests could not fail (sample fit, hard ends); one never touched the TV size buttons | Replaced `f61295c`, `1ae7063` |

Decision taken: App updates now lives only under Settings > App, not on the `/sources` route or the TV rail's Sources tab.

## QA critic findings

| # | Area | Finding | Status |
|---|---|---|---|
| 1 | states | The last Language row's failure sat behind the dial | Fixed `1ae7063` |
| 2 | a11y | Selected tab clipped at 1.3× with TalkBack tabs | Fixed `f61295c` |
| 3 | motion | Reduced motion still animates the Auto-skip row's fade (`AnimatedSwitcher` keeps its duration) | Fixed `3ec648f` |
| 4 | motion | On/Off words hard-cut while the thumb slides 120 ms | Fixed `3ec648f`: cross-fade |
| 5 | motion | The add form and the dial's hide-for-keyboard are hard cuts | Fixed `80e79e4`: shared `Unfold` |
| 6 | states | App has no loading skeleton, and a failed check looks like normal text with a Check button | Fixed `e96f93f` |
| 7 | craft | The language sheet is a bare button list, with a `✓` character for selection, no selected flag for TalkBack, and the current language isn't revealed | Fixed `17ae904` |
| 8 | craft | Lists end on a straight cut above the rim. Accepted fix: rows pass behind the curve, with 84 dp of list padding and hit testing only inside the rim | Fixed `b541fec` |
| 9 | a11y | Switch Access could lose the stop labels | Fixed `f61295c`; real behaviour is a device check |
| 10 | a11y | The failure announcement omitted Retry | Fixed `1ae7063` |
| 11 | craft | TV failure text was phone-sized | Fixed `1ae7063` |
| 12 | craft | Major ticks drawn where no stop exists | Fixed `f61295c` |
| 13 | craft | Three right edges in one column: 340, 336, about 332 dp | Fixed `3ec648f`: switches and chevrons at 340 with the stepper |
| 14 | craft | Auto-skip indent, as review item 9 | Fixed `3ec648f` |
| 15 | states | App doesn't say which version you have | Fixed `e96f93f`: the plugin's `getAppVersion` |
| 16 | distinct | The rim is faint (`outline` about 1.9:1 on `surface1`) | Waiting for the device check |
| 17 | evidence | `phone-sources-tail.png` captured blank overshoot | Fixed `3ec648f` |

Findings 3 to 8 and the craft nits are fixed on branch `settings-dial-findings` (2026-11-08), built by Claude with the user's agreement while Codex was unavailable, so Codex should re-review the visual changes. No second critic round has run, so round 1's FAIL still stands.
