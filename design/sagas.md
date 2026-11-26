# Saga watch orders

`lib/sagas.dart` holds 15 curated franchise orders (153 titles, films and series) for Quick Look and the Title page. It is display data only. Completion's "Next in this story" still uses `viewingOrders`/`storyLinks` in `lib/suggestions.dart`, and its regression tests pin that behaviour (`test/sagas_test.dart`).

## Rules

- Canonical IMDb IDs only. Every ID was resolved against the app's real Cinemeta endpoint on 2026-11-26; the evidence (name and release info per ID) is in `build/saga-identities.json`. Never infer an ID from a name at runtime.
- `lib/sagas.dart` is generated from that evidence. The names and years shown in the strip are Cinemeta's, bundled so the strip works offline. To change it, edit the generator input, re-verify and regenerate. Don't hand-edit names.
- Each title is in at most one saga (tested). A saga needs at least two entries.
- **Release order** is the premiere order: theatrical release for films, first-season premiere for series. A series appears once, at its first season.
- **Story order** is shown only where publishers or the fan community give one, and only as an alternative. It is editorial: recent MCU series (notably Wonder Man, Ironheart and Daredevil: Born Again) are placed differently by different guides, and there is no single official list I could verify. The strip calls it "Story", not "Official chronology".
- Unreleased titles are left out (Avengers: Doomsday, December 2026). Animated spin-off films and specials are left out unless they are a mainline entry (The War of the Rohirrim is in; Werewolf by Night and the Guardians Holiday Special are out).

## Sagas

| Saga | Entries | Story order |
|---|---|---|
| Marvel Cinematic Universe | 52 (films + Disney+ series through Spider-Man: Brand New Day) | Yes, Captain America: The First Avenger first; The Fantastic Four: First Steps (a separate universe) last |
| Star Wars | 18 (11 films + 7 live-action series) | Yes, The Acolyte first |
| X-Men (Fox) | 13, including Deadpool 1–2 and The New Mutants; Deadpool & Wolverine is MCU | No (its timeline is contested) |
| Wizarding World | 11 | Yes, Fantastic Beasts first |
| Middle-earth | 8, including The Rings of Power and The War of the Rohirrim | Yes, The Rings of Power first |
| Fast & Furious | 11 | Yes, with Tokyo Drift after Fast & Furious 6 |
| Mission: Impossible | 8 | No |
| John Wick | 6, including The Continental and Ballerina | Yes, The Continental first; Ballerina before Chapter 4 |
| Jurassic Park | 7 | No |
| The Dark Knight trilogy, Spider-Man trilogy, The Amazing Spider-Man, Transformers, Bumblebee and Rise of the Beasts, DC: Man of Steel to Justice League | 2–5 each | No. The last five mirror completion's existing continuities. |

## Sources

Checked 2026-11-26. Release orders come from Cinemeta's release info. The guides below were used for the story orders.

- MCU: [Man of Many: MCU chronological order](https://manofmany.com/entertainment/movies-tv/mcu-chronological-order), [Popverse: Marvel in order](https://www.thepopverse.com/movies-tv-marvel-in-order-mcu-cinematic-universe-studios-chronological-release), [Vandal: Marvel timeline](https://vandal.elespanol.com/en/marvel/marvel-timeline.html). They disagree on the newest series.
- Star Wars: [StarWars.com movies and series guide](https://www.starwars.com/news/star-wars-movies-and-series-guide), [CinemaBlend timeline](https://www.cinemablend.com/news/2486645/star-wars-timeline-explained-all-star-wars-movies-and-tv-shows-in-chronological-order), [AOL: when Andor, Skeleton Crew and more take place](https://www.aol.com/star-wars-timeline-confusing-acolyte-131529445.html).
- The existing Transformers, Spider-Man and DC continuities keep their publisher sources in `design/completion.md`.

Refresh this list when a new mainline entry is released, and say in the history entry which IDs were added and re-verified.
