**My ranking: 1. Cut Open, 2. The Title Edit, 3. Through the Cut.** Cut Open gives the slit the strongest purpose, feels cinematic, and has the lowest rendering cost.

The three generated boards are concept previews: some logo proportions still drift despite a correction pass. The exact geometry and measurements below are authoritative. Home artwork is illustrative, using token-coloured shapes rather than new image assets.

**Shared drawing rules**

- Every **0 ms** frame matches Android: `#080808`; centred **288 dp, 108-unit canvas**; solid `#D91C2B` path `M28,34H74L80,40V74H34L28,68Z`; negative slit `M40,65H50L68,43H58Z`. Only top-right and bottom-left corners are clipped.
- Coordinates below are dp on **360×640**. The visible initial mark is **138.67×106.67**, centred at `(180,320)`.
- Unless specified: **opacity 1, blur radius 0, `BlendMode.srcOver`, no gradient**. Holes use geometric clips, avoiding full-screen blend layers.
- **H** means the already-mounted Discover screen, stationary and fully opaque. Boards represent it with a hero poster, two poster rows, `#141414` surfaces, `#F4F7FA` Manrope text, `#B5B5B5` secondary text, and restrained red/warm artwork. The hero’s bottom gradient is `#080808` at opacity **0→1**.
- Entrance curve **E** = `Cubic(0.16,1,0.3,1)`; accelerating exit **X** = `Cubic(0.4,0,1,1)`.

**1 — Cut Open**  
*The slit becomes the opening between two cinema shutters; the red mark travels with them.*

No intro wordmark. Mechanical, deliberate motion with a quick release.

| Keyframe | Exactly what is drawn |
|---|---|
| **0 ms** | Fixed system frame described above. |
| **620 ms** | Original opaque red mark. H is visible only through the exact slit. Behind that hole, a **96 dp diameter radial gradient**, centred on the slit, runs from `#F3C46B` **10%→0%**; clipped to the hole, with **0 blur**. Everything outside the mark remains `#080808`. |
| **1080 ms** | Two opaque `#080808` shutter planes have separated perpendicular to the slash, exposing a **150 dp-wide diagonal aperture** containing H. Each corresponding portion of the original mark translates outward approximately **67 dp**, retaining its original geometry and solid red fill. Warm gradient is gone. No red overlaps the revealed home. |
| **1400 ms** | Both shutters and red fragments are beyond the viewport. H fills the screen; hero and rows are fully visible. |

**Phases and sound:** **0–620 ms**, E: a small clip expands from the slit centre to expose its full interior. **620–900 ms**, hold. **900–1400 ms**, X: shutters accelerate apart; their travel is calibrated to the 1080 ms aperture. **Sound accent: 900 ms**, exactly when separation begins.

**Across surfaces:** Keep the initial 288 dp canvas on all three sizes. On portrait, the opening reads as a tall cut; on landscape and TV, it exposes a wider slice of the hero. Calculate final shutter travel from the furthest viewport corner projected onto the slit normal, plus the mark’s extent, so **360×640, 640×360 and 960×540** all clear completely at 1400 ms.

**Cost:** Moving clips over a live home can be expensive. Keep home in its existing repaint boundary; animate only two opaque polygon masks and two clipped mark portions. No blur, poster movement, or per-frame text layout.

**Storyboard:**  
[C:\Users\PC\.codex\generated_images\01a1d47a-4f05-7991-a939-ad7786329c79\exec-d70ae45b-0538-4032-954b-aef447bb9700.png](C:/Users/PC/.codex/generated_images/01a1d47a-4f05-7991-a939-ad7786329c79/exec-d70ae45b-0538-4032-954b-aef447bb9700.png)

**2 — Through the Cut**  
*The camera advances through the negative slit, turning a tiny glimpse of cinema into the whole screen.*

No intro wordmark. Optical, immersive motion; the mark remains one intact vector.

| Keyframe | Exactly what is drawn |
|---|---|
| **0 ms** | Fixed system frame. |
| **660 ms** | Original red mark at its initial size. H appears through its exact slit. A slit-clipped radial gradient runs from `#F3C46B` **12%→0%**, with Gaussian **sigma 2 dp**, bounded to a **6 dp blur extent**. Red receives no highlight overlay. |
| **1050 ms** | The entire original vector is uniformly enlarged **5× about the slit centre**. Its negative slit exposes stationary, normal-sized H. Enlarged red regions remain solid and opaque; exterior regions remain `#080808`. Highlight and blur have been removed. |
| **1450 ms** | The enlarged slit contains every viewport corner. All intro geometry is outside the screen; H is fully visible. |

**Phases and sound:** **0–660 ms**, E: reveal H geometrically inside the slit and bring its bounded highlight to 12%. **660–900 ms**, hold; remove the highlight during the final **60 ms**. **900–1050 ms**, X: scale **1→5**. **1050–1450 ms**, continue accelerating through the cut, using a monotonic cubic with matched velocity at the join. **Sound accent: 900 ms**, when forward travel begins.

**Across surfaces:** Initial geometry is identical on portrait, landscape and TV. Choose the final scale by inverse-transforming all four viewport corners and checking that they lie inside the original slit. Conservative endpoints are approximately **48× portrait, 45× landscape, 66× TV**. Home never scales. The wider formats therefore feel like entering a cinema screen rather than zooming the interface.

**Cost:** Huge vector bounds and a growing blurred layer would be expensive. Transform the small cached path, clip painting to the viewport, and remove the bounded blur before scaling. Cull red geometry once it lies outside the viewport. No full-screen filter or offscreen texture.

**Storyboard:**  
[C:\Users\PC\.codex\generated_images\01a1d47a-4f05-7991-a939-ad7786329c79\exec-f088e6b9-0463-42de-8aaf-d1910240219e.png](C:/Users/PC/.codex/generated_images/01a1d47a-4f05-7991-a939-ad7786329c79/exec-f088e6b9-0463-42de-8aaf-d1910240219e.png)

**3 — The Title Edit**  
*The mark composes a Flick title card; an exposure originating in its slit cuts directly into the hero, then the rows.*

The only direction with an intro wordmark. Confident, editorial motion with distinct visual beats.

| Keyframe | Exactly what is drawn |
|---|---|
| **0 ms** | Fixed system frame. |
| **700 ms** | Mark uniformly scaled to **0.8×**, visible centre `(125,320)`. Beside it, **“Flick”**, Manrope ExtraBold **38 dp**, `#F4F7FA`, starts at `x197`, baseline `y335`. Letters are fully opaque and revealed by an expanding clip originating at the slit. Background stays `#080808`; no highlight, gradient or blur. |
| **1110 ms** | H is exposed across the hero/header region, **`x0–360, y0–350`**, and first-row window **`x20–340, y390–480`**. The hero exposure has completely occluded the title lockup. Remaining areas are opaque `#080808`; second row is still hidden. All exposed home content is at opacity 1. |
| **1380 ms** | All masks are removed. H shows its hero, both rows and navigation at full opacity. |

**Phases and sound:** **0–700 ms**, E: translate and scale the mark while geometrically uncovering the wordmark. **700–900 ms**, hold. **900–1040 ms**, X: expand the slit-shaped opening into the hero’s rectangular bounds. **1040–1110 ms**, linear: expose row one. **1110–1250 ms**, X: expose row two. **1250–1380 ms**, linear: clear the remaining mask. Total exit **480 ms**, shorter than the entrance. **Sound accent: 1040 ms**, when the hero completes its exposure; the rows receive only the sound’s decay.

**Across surfaces:** Centre the approximately **221 dp-wide lockup** on all three surfaces; it fits comfortably even in portrait. Derive reveal rectangles from the mounted layout: hero first, first content band second, remaining content last. Landscape uses its existing hero bounds; TV reveals the hero and five-column landing content, retaining the approved rail and focus treatment. Nothing reflows during the intro.

**Cost:** Repeated text layout and complex unions of clips are the main risks. Cache one wordmark `TextPainter`; keep home stationary; use at most three rectangular mask regions plus the brief slit-to-hero clip. No blur or animated poster painting.

**Storyboard:**  
[C:\Users\PC\.codex\generated_images\01a1d47a-4f05-7991-a939-ad7786329c79\exec-a5bfe8ee-59d8-40d6-b5c0-7f3e0463a7d7.png](C:/Users/PC/.codex/generated_images/01a1d47a-4f05-7991-a939-ad7786329c79/exec-a5bfe8ee-59d8-40d6-b5c0-7f3e0463a7d7.png)

For all three, tap, Select, Back or the screen-reader action immediately removes the overlay and stops sound. Reduced motion shows home immediately. Backgrounding ends the intro silently. Loading never extends the timeline: the reveal exposes home’s skeletons when necessary.

No shell commands were run. Local project guidance and backlog could not be read or updated through the available non-shell tools; project files remain unchanged.