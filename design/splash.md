# Startup intro: redesign brief

The user's verdict on the current intro (2026-11-13): "it looks appalling". This replaces it.

## What is wrong now
Renders: `build/intro/*.png` in the main checkout.
- The mark sits alone as a small flat red slab on black: no wordmark, no depth, nothing that says film.
- A thick tan beam with a brown blurred halo is painted *over* the red mark. Red under translucent yellow turns orange-brown, so the logo looks dirty at the moment it should look best.
- The beam is a straight stroke from corner to corner. It reads as a drawing error, not light.
- The last third is a murky half-faded mark and half-faded beam over a half-faded home screen. Three things under 50% opacity at once.
- Easing is ease-out on every phase, including the exit, so nothing has weight.

## Job
One moment, seen once per cold start, that says "Flick" and "cinema" and then gets out of the way. Rare, so it may carry delight; it must never feel like a wait.

## Fixed constraints
- **First frame is given.** Android shows its own splash before Flutter draws: background `#080808`, and the mark (`M28,34H74L80,40V74H34L28,68Z` with the slit `M40,65H50L68,43H58Z`, 108-unit canvas) at 288 dp, centred, solid `#D91C2B`. The intro's first frame must match it exactly, or the mark jumps. A direction may propose a different static mark for that system frame, but it can only be one static, centred vector on `#080808`.
- **Last frame is given.** The Discover home screen, already mounted underneath with focus set. The intro reveals it; it does not navigate.
- **Length:** 1.8 s at most; 1.2-1.5 s preferred. A sound cue (short synthesized swell with one accent) plays with it; say at which millisecond the accent should land.
- **Skippable** at any moment by tap, remote Select/Back or a screen-reader action: the skip cuts straight to home. Under reduced motion there is no intro at all.
- **Surfaces:** phone portrait 360x640, phone landscape 640x360, Android TV and Windows 960x540. One design, centred, that holds at all three.
- **Afterglow tokens only:** background `#080808`, surface `#141414`, text `#F4F7FA`, secondary text `#B5B5B5`, accent red `#D91C2B`, warm highlight `#F3C46B`. Fonts in the app: Manrope (UI), a mono for numbers. No new colours, no new fonts, no image assets, no packages: it is drawn in a Flutter `CustomPainter` (paths, gradients, blur mask filters, clips, blend modes, text).
- Runs while the app is still loading its first catalog, on low-end phones. Nothing that needs a full-screen blur per frame.

## The identity that stays
The Light Cut mark was approved by the user on 2026-10-29: a red screen with two clipped corners and a "/" slit of negative space. The slash is used across the app as the "selected" marker. Directions animate this mark; they do not redraw it. Whether the "Flick" wordmark appears is open.

## States
| State | Behaviour |
|---|---|
| Normal cold start | Intro plays once, home is revealed |
| Skipped | Cut to home, sound stops |
| Reduced motion | No intro; home at once |
| App backgrounded mid-intro | Ends silently; no replay on return |
| Home not ready (still loading) | Intro still ends on time; home shows its own skeletons |

No scrolling, no text to read beyond an optional wordmark, no controls.

## Interaction notes
- No haptic: nothing was pressed.
- The reveal should come *from the slit*, because the slit is the identity. The home screen arriving through or along the cut is a stronger idea than a crossfade.
- Exit faster than entrance. The mark must never linger half-transparent.

## Applied
- emil-design-eng: rare moments may carry delight; never ease-in on an entrance; exits faster than entrances; nothing appears from scale 0; opacity should not linger; review frame by frame.
- apple-design: motion hints at where things are going; materialize rather than fade; harmony of sound and picture on the same frame; reduced motion gets a calm equivalent; avoid abrupt brightness jumps.
- ui-ux-pro-max: motion conveys cause and effect; animate one or two key elements; never block input; tokens for colour and duration; opacity threshold (no lingering under 0.2).
