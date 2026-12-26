**Reel Ledger v2** retains the editorial structure. **Transport Dock** and **Open Gate** replace the killed directions with distinct compositions.

All three use only Afterglow colours, Manrope styles and existing `monoStyle`. Decorative slashes are removed. Artwork appears only in player/episode contexts.

**Shared specification**

| Component | Specification |
|---|---|
| Primary | `accent` / `onAccent`; 48 dp high, 16 dp horizontal padding |
| Secondary | `surface2` / `textPrimary`; same sizing, filled |
| Quiet | `textPrimary`, transparent idle background; 48 dp target |
| Danger | `danger` / `background`; same sizing as primary |
| Icon | 48 dp target; Windows 32 dp visual. Play uses `playBg` / `playFg` |
| Pressed | Whole control scales to 0.97 on pointer-down |
| TV focus | Visible token-derived **FocusTint**, 4 dp `surface2` backing where needed, and 1.03 lift; no button outline |
| Disabled | 38% opacity, disabled semantics |
| Busy | Label/icon becomes progress; measured width and height hold; original fill remains; announce “Retrying” |

Notice sentences use `cardTitle`; causes use `body`; metadata uses `metadata`. Count `00` is 20 dp maximum; episode `E04` is 16 dp mono. Sentences remain dominant.

Phone notice width is **320 dp within 20 dp page gutters**. Blocks are content-sized, approximately **120–152 dp high**. Inline rows start at **80 dp**, growing for wrapping; Retry occupies a stable **88×48 dp trailing cell**.

Every direction covers these alternate states:

| Context | Sentence and actions |
|---|---|
| Search | Nothing found for “dune” — **Clear search** |
| Catalog error | Couldn’t load these titles — **Retry** |
| Offline | You’re offline — **Retry**, quiet **Downloads** |
| Source error | Torrentio didn’t answer · Timed out — **Retry** |
| Empty streams | No streams for this episode — **Refresh**, quiet **Add a source** |
| Playback failure | Couldn’t play this video · This server stopped responding. — **Retry**, quiet **Choose another server** |

Back appears once, in player chrome. Phone boards show alternate specimens outside the device; they do not imply added scrolling.

**Shared Up Next structure**

Maximum width **360 dp**, padding **12 dp**:

1. Identity: **E04 → 96×54 dp thumbnail → title**.
2. **48 dp full-width Next row** containing the single linear countdown fill; seconds occupy a fixed **48 dp trailing cell**, using tabular figures.
3. Watch credits and Autoplay, with a visible **48×24 dp switch** and white thumb.

Counting starts at 10 seconds. Finding replaces the action contents with progress and “Finding next episode…”. Failed thumbnails remove both image and gap so text takes the width. The boards show each variant separately.

**Shared motion**

- Press **120 ms**, release **90 ms**, `Cubic(0.23, 1, 0.32, 1)`. Keyboard/remote activation skips press animation.
- Notices: **180 ms** fade plus 8 dp rise; exit **120 ms**.
- Up Next: **200/150 ms**, bottom-right origin, opacity plus 8 dp rise and 0.96→1 scale.
- State crossfades: **180 ms**; optional ≤2 px midpoint blur.
- Internal movement: `Cubic(0.77, 0, 0.175, 1)`. Countdown remains linear.
- Reduced motion: opacity only; countdown steps once per second. No ripple or stagger. Any card interaction stops countdown; TV focus is never stolen.

---

**A. Reel Ledger v2 — Recovery occupies a stable editorial column.**

**Surface and radius:** square ledger blocks, `background` with `outline` structural rules; controls **8 dp**, artwork **8 dp**. Square blocks preserve column alignment; rounded controls identify interactive areas. Elevation stays flat.

**Glyph family:** fine **1.5 dp squared-terminal** strokes. Search uses a squared lens; source failure an open server socket; offline separated receiver arcs; no streams empty sprocket rails; playback a circular broken reel with a displaced rim segment. No diagonal strike.

| Component | Direction-specific specification |
|---|---|
| Button kit | Radius 8; busy uses three advancing sprocket segments |
| Block notices | Padding 16; 32 dp gutter plus 12 dp gap. Search shows small `00` only. Error/offline show cause glyph only |
| Inline notices | Ruled rows; no stream ordinals. Sentence/cause column and stable trailing Retry cell |
| Up Next | Square `surface1` body; identity columns remain fixed across counting, finding and thumbnail failure |
| Full-player failure | Centred block up to **600 dp**, all contents left-aligned. **48 dp gutter** holds mono `E04` above a **24 dp broken reel**. A 16 dp gap separates the sentence → cause → action column. Retry and quiet server choice share that column |

**Motion personality:** measured, with stationary alignment anchors. Sprocket segments advance in 180 ms steps.

**Signature interaction:** Retry changes only the action cell; the source identity and neighboring rows remain stationary as returned content crossfades into place.

---

**B. Transport Dock — Information stays open; recovery lives in tactile transport controls.**

**Surface and radius:** text sits directly on `background`. Recovery docks use a flat `surface2` strip; standalone controls use **12 dp**, artwork **8 dp**, dock edges **square**. These distinguish a control group from its individual touch pads.

**Glyph family:** compact **solid 24 dp forms** with negative-space gaps. Search is a thick lens; source failure separated socket halves; offline interrupted signal wedges and a detached receiver; no streams an empty transport slot; playback a broken solid reel with a missing rim wedge.

| Component | Direction-specific specification |
|---|---|
| Button kit | Radius 12; busy becomes two short travelling transport segments |
| Block notices | Padding 16; glyph shares the sentence baseline. A **48 dp action dock** follows after 12 dp, with primary and quiet regions |
| Inline notices | Open information row with a trailing **88×48 dp recovery pad**; empty streams uses Refresh and Add a source in one dock |
| Up Next | Single `surface1` body with a full-width transport action; no enclosing secondary card |
| Full-player failure | Centred composition up to **600 dp**, split into broad **45/55 zones**, separated by 24 dp. Left: episode context and two-line sentence. Right: small broken reel, cause and recovery controls. Zones stack on narrow layouts |

**Motion personality:** direct and physical. Controls respond immediately; surrounding information stays still.

**Signature interaction:** the pressed recovery pad becomes its transport progress mark in place, then releases directly into returned content without an intermediate confirmation state.

---

**C. Open Gate — A compact open frame gives the interruption a defined place.**

**Surface and radius:** `background` stays exposed. Four short **8 dp `outline` corner marks** define the message area. Notice corners are square; controls use **12 dp**, artwork **8 dp**, and the single Up Next surface uses **4 dp**, derived from `grid`. No nested surfaces.

**Glyph family:** open **2 dp geometric strokes**. Search uses an open lens; source failure a socket missing its connection pin; offline separated brackets and a signal dot; no streams an empty film gate; playback a broken circular reel.

| Component | Direction-specific specification |
|---|---|
| Button kit | Radius 12; busy uses three small gate apertures filling sequentially |
| Block notices | Padding 16; sentence at upper-left, recovery actions at lower-right within the same open frame |
| Inline notices | Compact open row treatment; Retry stays in its fixed trailing cell. Empty streams retains the same compact frame |
| Up Next | `surface1` body, radius 4, with subtle corner marks; shared identity, full-height countdown row and switch |
| Full-player failure | Centred open frame up to **560 dp**, padding 16. A **24 dp broken reel** sits inline with the left-aligned sentence; cause follows below. Retry and quiet server choice attach to the lower-right |

**Motion personality:** architectural and calm. Notices enter as one object; only the occasional Up Next entrance lets corner marks settle by 4 dp within its 200 ms transition.

**Signature interaction:** successful recovery dissolves the message and corner marks together, revealing playback through the same bounded space.

**Six final boards — absolute paths**

| Direction | Portrait phone board | Landscape player board |
|---|---|---|
| Reel Ledger v2 | [Phone](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-75a9ef6a-b8d2-4981-a691-ef755896ee8a.png>) | [Player](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-608160fd-a328-4f54-b954-95dce12a48af.png>) |
| Transport Dock | [Phone](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-8a7d6b40-ae69-466e-b56e-d52830957b62.png>) | [Player](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-00ecbe3a-05aa-4184-9fa6-359deaf4ec3b.png>) |
| Open Gate | [Phone](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-a71a3653-3169-48e2-861f-00d693a66eb6.png>) | [Player](<C:/Users/PC/.codex/generated_images/01a21989-561a-7cd2-8626-9550d84e645f/exec-1573bc76-c015-41d2-85ec-68780136d43d.png>) |

I applied the findings pasted in your message; the report attachment wasn’t accessible through the available non-shell tools. No shell commands or repository changes were made. The renders are concept boards; exact 360 dp/1.3× layout still requires Flutter verification.