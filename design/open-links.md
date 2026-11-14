# Open with Flick: links from other apps

## The job
Other apps can hand Flick a link: a magnet, a `.torrent` file, a video URL, shared text, or a `stremio://` addon link. Flick asks first, then does what the viewer chose. No new visual design: the existing sheet (`showFlickSheet`) and buttons only.

## Inputs
| Input | Android intent | Becomes |
|---|---|---|
| `magnet:` link | VIEW + BROWSABLE | torrent: "Open this torrent?" then `TorrentScreen` |
| `.torrent` file | VIEW, `content:` URI, `application/x-bittorrent` | native reads at most 10 MiB, builds a magnet (info-hash and name; no trackers), then as above |
| Video URL | VIEW, `http`/`https`/`content:` with `video/*` | video: "Play this link?" then `play()` |
| Shared text | SEND `text/plain` | the first `magnet:` or `http(s)` link in it; an http(s) link has no mime type, so it is a video URL |
| `stremio://host/path` | VIEW + BROWSABLE | addon: `https://host/path` into `Addons.add`: "Add this source?" |
| Anything else (`javascript:`, `intent:`, `file:`, `ftp:`, a `.torrent` URL, bad magnets, unreadable files) | n/a | the same sheet with a short message and Close; no connection is made |

`content:` video works because media_kit opens `content://` through its Android helper (file descriptor). No web host is claimed. Flutter's own deep linking is off (`flutter_deeplinking_enabled=false`), or it would push these URLs as route names.

## The confirmation rule
Every link is confirmed. Nothing connects, plays or installs until the viewer presses a button. Any app or web page can fire these intents, so the sheet is the trust boundary: it shows what arrived in full (wrapped, never truncated) with one primary action and Cancel. On TV initial focus is on Cancel, so a stray Select opens nothing. Dismissing the sheet is Cancel. Links are never logged.

## State matrix (the sheet)
| State | Shown |
|---|---|
| Asking | heading, "Another app sent this", the full link, Cancel and the primary button |
| Waiting (addon add) | primary button disabled and reads "Adding…" |
| Failure (addon add, including offline) | inline error under the link; the sheet stays open; primary reads "Retry" |
| Success (addon add) | "Source added" and the addon's name, Close |
| Unsupported / unreadable file | message and Close |
| Offline, torrent or video | goes on to `TorrentScreen` / the player, which handle it |
| Several links | a second link waits; it shows after the first closes. A link during playback opens the sheet over the player, which keeps playing; Cancel leaves it as it was |

The first link of a cold start waits for the splash handoff (`SplashHandoff.duration`), so the sheet appears over home.

## Decisions
- Cut: remembering "always open from this app". Always confirm, for safety.
- Cut: downloading `https://.../x.torrent` links. A shared `.torrent` URL gets the unsupported message telling the viewer to open the file itself. Add it if people ask.
- Cut: `file:` URIs. They need storage permission.
- Kept: confirmation on every link, because any app can fire these intents.
- A bare video link plays with a non-canonical id (`incoming`) and type `other`: it stays out of viewing history, the movie queue and subtitle lookups, so the URL never reaches an addon.
- Native keeps one pending link; `take` returns and clears it. Two links before Dart is listening keep only the last.

Applied: ui-ux-pro-max `escape-routes`, `error-recovery`, `long-token-wrapping`, `focus-management`; apple-design Agency and Responsibility (consent at the moment it matters).

## Not tested
`PlayerScreen` cannot be pumped (native libmpv), so routing is tested up to the `open` call. The native intent handling, the `.torrent` read and `play()` itself have no Dart test; the pure Kotlin parts are in `IncomingLinkTest`.
