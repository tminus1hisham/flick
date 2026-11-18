# Reported UI issues

Implemented on 2026-11-18. Verification evidence and remaining device checks are recorded in `status-history.md` and `../improvements.md` items 12 and 24.

- **Desktop fullscreen:** leaving the last player restores the window state from before playback, including an entry request still in flight. An app already fullscreen stays fullscreen.
- **Icon buttons:** icon-only actions have transparent backgrounds and enlarge on hover. Keyboard/TV focus indicators, disabled states, labels and touch targets remain. Reduced motion disables enlargement.
- **Selection slashes:** the shared marker keeps its proportions under stretched constraints. Choices reserve marker space; Picture marks the text below its preview, and subtitle markers align with the language label.
- **Search:** desktop hover reveals an inline field without navigation or focus theft. Clicking the Search action focuses it; phone/TV activation opens search ready to type. Results update after a 300 ms typing pause. Clearing returns to browsing; desktop Back/Escape closes inline search.
- **Pull-to-refresh:** feedback follows the drag and fades out, repeated requests share one pending refresh, and existing Home/catalog/Anime/Live results remain visible while refreshing. Sport changes still clear the previous results. Existing request timeouts and failure feedback remain.

Remaining: physical Windows/phone/TV mouse, touch, keyboard/remote and screen-reader acceptance, including slow-network refresh smoothness. No application was installed or user device controlled for this work.
