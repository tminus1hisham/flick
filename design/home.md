# Discover home — approved Netflix-style direction

**Changed 2026-12-26 by `design/title-home.md`, which wins where the two differ:** Favourites merged into My List, Continue Watching before the hero, no Anime or Live pills, no trailer button or genres on the hero, and Movies/Shows filter the personal rows too.

Approved 2026-11-03: replace the landing page on phone and Android TV, retain Browse/search, rotate movie picks, inline muted previews, separate My List and Favourites, and use existing catalog popularity ordering.

## TV and desktop refinement (2026-11-15)

Home keeps the existing content, catalog ordering and interactions with a quieter cinematic hierarchy. The desktop rail is 64 dp collapsed / 192 dp expanded; TV is 108 / 224 dp with overscan clearance. Both overlay expanded labels without shifting the content, retain the 24 dp content gap and 48 dp targets, and use 20 dp icons with 16 dp labels.

Home-only desktop/TV type is: brand 22/24 dp, hero 24/28 dp, section headings 18/20 dp and poster captions 14 dp. Logos fit within 220×56 / 240×64 dp; the synopsis is at most 480/560 dp wide. Artwork heroes have a 360/320 dp minimum height, grow with content, and use 24 dp internal padding plus horizontal and vertical readability gradients. Loading uses the same minimum height. Trailer details remain below the video with its controls unobstructed.

Poster sizes and 16 dp gaps are retained; row headings align with the artwork and adjacent sections have 28 dp vertical padding in total. Continue Watching opts into Home styling without changing Browse. Phone geometry and typography are retained. `FlickHome` holds Home tokens; the rest of the TV type scale remains unchanged.

## Experience and states

The vertically scrolling home contains the Flick mark/wordmark, Search and a dedicated playback queue icon beside it, category pills, a featured carousel, existing Continue Watching, nonempty My List and Favourites, Popular Movies, Popular Series, and other enabled movie/series catalogs with source labels. Settings is a phone bottom tab and the bottom TV rail destination, containing the persisted autoplay preview preference and Viewing history. TV Sources remains a separate rail destination. Rankings use provider ordering; no live, regional, or audience-measured Top 10 claim is made. See all opens the existing catalog feed. Browse retains type/genre filters, submitted search and pagination.

Home shows all catalog rows. Movies and Shows filter catalog rows by type without hiding personal rows. Home/Movies feature movies; Shows features series. Anime and Live select existing shell destinations through optional callbacks. Phone bottom navigation and the TV rail remain. Discover retains its filter, loaded catalog pages and scroll position across shell tab changes. Filters are session-only. Up to five distinct featured titles are shuffled once per catalog per home session; only those candidates request full metadata. Source changes and refresh invalidate the session caches. Independent catalog failures retain Retry and do not remove personal rows.

Artwork heroes use a backdrop/poster fallback, bottom gradient, metadata logo (readable text on load failure), two-line synopsis and at most three genre badges. Watch Now opens the existing title/source/resume flow, preserving provider selection; it does not automatically choose a stream. My List is a labelled saved-state action with inline failure feedback. More Info and Watch Trailer remain secondary actions. During a preview, these details sit beneath the video: YouTube controls/branding remain unobstructed and video height is at least 200dp. Missing artwork uses the house skeleton; missing metadata retains title actions.

Previous, Next and Pause/Resume rotation remain explicit controls beside centered slide indicators with a spoken slide count. Phone artwork accepts horizontal swipe navigation. These controls govern carousel rotation, not trailer playback. New movie/series hero data shares catalog page requests with its row. Poster rows are unnumbered, use compact rounded 2:3 artwork and two-line captions, and retain provider catalog ordering. See all is an accent text-and-arrow link beside a wrapping heading.

All colours, typography, focus/reveal, corner radii and transitions reuse Afterglow and the focus kit. Every action meets the 48dp minimum target. The phone fits a 360x640 viewport by scrolling; larger text wraps the primary actions. TV uses a wide hero, TV typography, safe-area spacing, mounted horizontal row cells, remote focus rings/reveal and focus restoration. Cards have no Hero tags, avoiding collisions when a title appears several times. Saving failures retain/revert the previous collection as appropriate.

## Preview lifecycle

Settings places Autoplay previews and Viewing history side by side in one row, with wrapping labels and at least 48dp targets. It also embeds the complete existing Sources interface below that row: built-in addon switches, user-added sources with Remove/Undo, the manifest-link form and App updates. It shares the same scrolling surface, source operations and error feedback as the standalone Sources page.

Artwork rotates after ten seconds; a playing trailer advances on completion. Previous/Next and Pause/Resume rotation are explicit actions. Focus, hover and pointer interaction independently suspend rotation. Reduced motion disables automatic rotation and previews. Autoplay previews is persisted in Settings, off by default; every enabled preview starts muted. Category pills have compact 32dp surfaces within touch targets of at least 48dp.

Only one preview platform view exists. Tab activity, app lifecycle, route coverage and the actual video area's intersection with the scroll viewport govern mounting. Opening a title, Browse, history, queue or Continue Watching suspends previews. Returning restores the home and its scroll position. The native Activity also pauses preview WebViews on pause and destroys them on teardown. Previews never use movie playback, history, PiP or Up Next.

The Android platform view uses the existing WebKit dependency. YouTube uses its official IFrame API, visible controls/branding and a package-derived HTTPS document origin/referrer; title actions sit outside the video. Player height is at least 200dp. Validated direct HTTP(S) trailers use an HTML video element; HTTP video gets an HTTP document base to avoid mixed-content blocking. No scraping, stream extraction or JavaScript interface exposes app capabilities to trailers. A startup deadline, blocked autoplay or playback error restores artwork. Watch Trailer opens the external link; launch failure shows the URL inline.

## Data and compatibility

`Meta.trailers` contains validated `Trailer` records parsed from both `trailers` and `trailerStreams`. Existing metadata fakes include the field. Catalog pages are fetched lazily and shared between the banner and movie row; duplicates are removed within a row using content identity. Source changes invalidate the home session and cached pages.

`Saved.myList`, `inMyList` and `toggleMyList` persist a separate `myList` preference. Existing favourites/likes remain in their original preferences. My List and favourite comparisons retain custom catalog ownership while canonical IDs remain shared. Legacy unscoped custom entries remain unscoped. Saved-title likes and movie-queue deduplication remain backlog item 9 and are outside this change.

## Device acceptance still required

No connected device/emulator was available during implementation. Native compilation and widget tests cannot establish decoded video, YouTube autoplay availability, TV WebView remote navigation, accessibility or background audio behaviour on hardware. Verify phone/TV mute and controls, autoplay blocked/region-restricted/unavailable WebView fallback, direct HTTP(S) playback, scrolling offscreen, tab/route changes, background/resume and repeated carousel changes without leaked audio/views. Use TalkBack, physical remote and 1.3× text. Obtain permission before controlling the user's physical device or using paid mobile data.
