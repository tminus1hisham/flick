/// Curated franchise watch orders shown in Quick Look and on Title: films and series, release order with an optional
/// story order. Display only; completion's successor stays with `nextStoryId` in suggestions.dart.
typedef SagaEntry = ({String id, String type, String name, String year});

class Saga {
  const Saga(this.name, this.release, {this.story});
  final String name;
  final List<SagaEntry> release;
  /// The same IDs in in-universe order, where one is published.
  final List<String>? story;

  List<SagaEntry> ordered({required bool story}) => story && this.story != null
    ? [for (final id in this.story!) release.firstWhere((e) => e.id == id)]
    : release;
}

/// Canonical IMDb IDs only: a Kitsu, custom-addon or episode ID (`tt…:1:2`) matches nothing.
Saga? sagaFor(String id) {
  for (final saga in sagas) {
    if (saga.release.any((e) => e.id == id)) return saga;
  }
  return null;
}

// GENERATED from build/saga-identities.json (every ID checked against Cinemeta, 2026-11-26); sources in design/sagas.md.
const sagas = <Saga>[
  Saga('Marvel Cinematic Universe', [
    (id: 'tt0371746', type: 'movie', name: 'Iron Man', year: '2008'),
    (id: 'tt0800080', type: 'movie', name: 'The Incredible Hulk', year: '2008'),
    (id: 'tt1228705', type: 'movie', name: 'Iron Man 2', year: '2010'),
    (id: 'tt0800369', type: 'movie', name: 'Thor', year: '2011'),
    (id: 'tt0458339', type: 'movie', name: 'Captain America: The First Avenger', year: '2011'),
    (id: 'tt0848228', type: 'movie', name: 'The Avengers', year: '2012'),
    (id: 'tt1300854', type: 'movie', name: 'Iron Man 3', year: '2013'),
    (id: 'tt1981115', type: 'movie', name: 'Thor: The Dark World', year: '2013'),
    (id: 'tt1843866', type: 'movie', name: 'Captain America: The Winter Soldier', year: '2014'),
    (id: 'tt2015381', type: 'movie', name: 'Guardians of the Galaxy', year: '2014'),
    (id: 'tt2395427', type: 'movie', name: 'Avengers: Age of Ultron', year: '2015'),
    (id: 'tt0478970', type: 'movie', name: 'Ant-Man', year: '2015'),
    (id: 'tt3498820', type: 'movie', name: 'Captain America: Civil War', year: '2016'),
    (id: 'tt1211837', type: 'movie', name: 'Doctor Strange', year: '2016'),
    (id: 'tt3896198', type: 'movie', name: 'Guardians of the Galaxy: Vol. 2', year: '2017'),
    (id: 'tt2250912', type: 'movie', name: 'Spider-Man: Homecoming', year: '2017'),
    (id: 'tt3501632', type: 'movie', name: 'Thor: Ragnarok', year: '2017'),
    (id: 'tt1825683', type: 'movie', name: 'Black Panther', year: '2018'),
    (id: 'tt4154756', type: 'movie', name: 'Avengers: Infinity War', year: '2018'),
    (id: 'tt5095030', type: 'movie', name: 'Ant-Man and the Wasp', year: '2018'),
    (id: 'tt4154664', type: 'movie', name: 'Captain Marvel', year: '2019'),
    (id: 'tt4154796', type: 'movie', name: 'Avengers: Endgame', year: '2019'),
    (id: 'tt6320628', type: 'movie', name: 'Spider-Man: Far from Home', year: '2019'),
    (id: 'tt9140560', type: 'series', name: 'WandaVision', year: '2021'),
    (id: 'tt9208876', type: 'series', name: 'The Falcon and the Winter Soldier', year: '2021'),
    (id: 'tt9140554', type: 'series', name: 'Loki', year: '2021'),
    (id: 'tt3480822', type: 'movie', name: 'Black Widow', year: '2021'),
    (id: 'tt9376612', type: 'movie', name: 'Shang-Chi and the Legend of the Ten Rings', year: '2021'),
    (id: 'tt10168312', type: 'series', name: 'What If...?', year: '2021'),
    (id: 'tt9032400', type: 'movie', name: 'Eternals', year: '2021'),
    (id: 'tt10160804', type: 'series', name: 'Hawkeye', year: '2021'),
    (id: 'tt10872600', type: 'movie', name: 'Spider-Man: No Way Home', year: '2021'),
    (id: 'tt10234724', type: 'series', name: 'Moon Knight', year: '2022'),
    (id: 'tt9419884', type: 'movie', name: 'Doctor Strange in the Multiverse of Madness', year: '2022'),
    (id: 'tt10857164', type: 'series', name: 'Ms. Marvel', year: '2022'),
    (id: 'tt10648342', type: 'movie', name: 'Thor: Love and Thunder', year: '2022'),
    (id: 'tt10857160', type: 'series', name: 'She Hulk: Attorney at Law', year: '2022'),
    (id: 'tt9114286', type: 'movie', name: 'Black Panther: Wakanda Forever', year: '2022'),
    (id: 'tt10954600', type: 'movie', name: 'Ant-Man and the Wasp: Quantumania', year: '2023'),
    (id: 'tt6791350', type: 'movie', name: 'Guardians of the Galaxy Vol. 3', year: '2023'),
    (id: 'tt13157618', type: 'series', name: 'Secret Invasion', year: '2023'),
    (id: 'tt10676048', type: 'movie', name: 'The Marvels', year: '2023'),
    (id: 'tt13966962', type: 'series', name: 'Echo', year: '2023'),
    (id: 'tt6263850', type: 'movie', name: 'Deadpool & Wolverine', year: '2024'),
    (id: 'tt15571732', type: 'series', name: 'Agatha All Along', year: '2024'),
    (id: 'tt14513804', type: 'movie', name: 'Captain America: Brave New World', year: '2025'),
    (id: 'tt18923754', type: 'series', name: 'Daredevil: Born Again', year: '2025'),
    (id: 'tt20969586', type: 'movie', name: 'Thunderbolts*', year: '2025'),
    (id: 'tt13623126', type: 'series', name: 'Ironheart', year: '2025'),
    (id: 'tt10676052', type: 'movie', name: 'The Fantastic Four: First Steps', year: '2025'),
    (id: 'tt21066182', type: 'series', name: 'Wonder Man', year: '2026'),
    (id: 'tt22084616', type: 'movie', name: 'Spider-Man: Brand New Day', year: '2026'),
  ], story: ['tt0458339', 'tt4154664', 'tt0371746', 'tt1228705', 'tt0800080', 'tt0800369', 'tt0848228', 'tt1981115', 'tt1300854', 'tt1843866', 'tt2015381', 'tt3896198', 'tt2395427', 'tt0478970', 'tt3498820', 'tt3480822', 'tt1825683', 'tt2250912', 'tt1211837', 'tt3501632', 'tt5095030', 'tt4154756', 'tt4154796', 'tt9140554', 'tt10168312', 'tt9140560', 'tt9208876', 'tt9376612', 'tt9032400', 'tt6320628', 'tt10872600', 'tt9419884', 'tt10160804', 'tt10234724', 'tt9114286', 'tt13966962', 'tt10857160', 'tt10857164', 'tt10648342', 'tt10954600', 'tt6791350', 'tt13157618', 'tt10676048', 'tt15571732', 'tt6263850', 'tt18923754', 'tt14513804', 'tt20969586', 'tt13623126', 'tt21066182', 'tt22084616', 'tt10676052']),
  Saga('Star Wars', [
    (id: 'tt0076759', type: 'movie', name: 'Star Wars: Episode IV - A New Hope', year: '1977'),
    (id: 'tt0080684', type: 'movie', name: 'Star Wars: Episode V - The Empire Strikes Back', year: '1980'),
    (id: 'tt0086190', type: 'movie', name: 'Star Wars: Episode VI - Return of the Jedi', year: '1983'),
    (id: 'tt0120915', type: 'movie', name: 'Star Wars: Episode I - The Phantom Menace', year: '1999'),
    (id: 'tt0121765', type: 'movie', name: 'Star Wars: Episode II - Attack of the Clones', year: '2002'),
    (id: 'tt0121766', type: 'movie', name: 'Star Wars: Episode III - Revenge of the Sith', year: '2005'),
    (id: 'tt2488496', type: 'movie', name: 'Star Wars: Episode VII - The Force Awakens', year: '2015'),
    (id: 'tt3748528', type: 'movie', name: 'Rogue One: A Star Wars Story', year: '2016'),
    (id: 'tt2527336', type: 'movie', name: 'Star Wars: Episode VIII - The Last Jedi', year: '2017'),
    (id: 'tt3778644', type: 'movie', name: 'Solo: A Star Wars Story', year: '2018'),
    (id: 'tt8111088', type: 'series', name: 'The Mandalorian', year: '2019'),
    (id: 'tt2527338', type: 'movie', name: 'Star Wars: Episode IX - The Rise of Skywalker', year: '2019'),
    (id: 'tt13668894', type: 'series', name: 'The Book of Boba Fett', year: '2021'),
    (id: 'tt8466564', type: 'series', name: 'Obi-Wan Kenobi', year: '2022'),
    (id: 'tt9253284', type: 'series', name: 'Andor', year: '2022'),
    (id: 'tt13622776', type: 'series', name: 'Ahsoka', year: '2023'),
    (id: 'tt12262202', type: 'series', name: 'The Acolyte', year: '2024'),
    (id: 'tt20600980', type: 'series', name: 'Skeleton Crew', year: '2024'),
  ], story: ['tt12262202', 'tt0120915', 'tt0121765', 'tt0121766', 'tt3778644', 'tt8466564', 'tt9253284', 'tt3748528', 'tt0076759', 'tt0080684', 'tt0086190', 'tt8111088', 'tt13668894', 'tt20600980', 'tt13622776', 'tt2488496', 'tt2527336', 'tt2527338']),
  Saga('X-Men', [
    (id: 'tt0120903', type: 'movie', name: 'X-Men', year: '2000'),
    (id: 'tt0290334', type: 'movie', name: 'X2: X-Men United', year: '2003'),
    (id: 'tt0376994', type: 'movie', name: 'X-Men: The Last Stand', year: '2006'),
    (id: 'tt0458525', type: 'movie', name: 'X-Men Origins: Wolverine', year: '2009'),
    (id: 'tt1270798', type: 'movie', name: 'X-Men: First Class', year: '2011'),
    (id: 'tt1430132', type: 'movie', name: 'The Wolverine', year: '2013'),
    (id: 'tt1877832', type: 'movie', name: 'X-Men: Days of Future Past', year: '2014'),
    (id: 'tt1431045', type: 'movie', name: 'Deadpool', year: '2016'),
    (id: 'tt3385516', type: 'movie', name: 'X-Men: Apocalypse', year: '2016'),
    (id: 'tt3315342', type: 'movie', name: 'Logan', year: '2017'),
    (id: 'tt5463162', type: 'movie', name: 'Deadpool 2', year: '2018'),
    (id: 'tt6565702', type: 'movie', name: 'X-Men: Dark Phoenix', year: '2019'),
    (id: 'tt4682266', type: 'movie', name: 'The New Mutants', year: '2020'),
  ]),
  Saga('Wizarding World', [
    (id: 'tt0241527', type: 'movie', name: 'Harry Potter and the Sorcerer\'s Stone', year: '2001'),
    (id: 'tt0295297', type: 'movie', name: 'Harry Potter and the Chamber of Secrets', year: '2002'),
    (id: 'tt0304141', type: 'movie', name: 'Harry Potter and the Prisoner of Azkaban', year: '2004'),
    (id: 'tt0330373', type: 'movie', name: 'Harry Potter and the Goblet of Fire', year: '2005'),
    (id: 'tt0373889', type: 'movie', name: 'Harry Potter and the Order of the Phoenix', year: '2007'),
    (id: 'tt0417741', type: 'movie', name: 'Harry Potter and the Half-Blood Prince', year: '2009'),
    (id: 'tt0926084', type: 'movie', name: 'Harry Potter and the Deathly Hallows: Part 1', year: '2010'),
    (id: 'tt1201607', type: 'movie', name: 'Harry Potter and the Deathly Hallows: Part 2', year: '2011'),
    (id: 'tt3183660', type: 'movie', name: 'Fantastic Beasts and Where to Find Them', year: '2016'),
    (id: 'tt4123430', type: 'movie', name: 'Fantastic Beasts: The Crimes of Grindelwald', year: '2018'),
    (id: 'tt4123432', type: 'movie', name: 'Fantastic Beasts: The Secrets of Dumbledore', year: '2022'),
  ], story: ['tt3183660', 'tt4123430', 'tt4123432', 'tt0241527', 'tt0295297', 'tt0304141', 'tt0330373', 'tt0373889', 'tt0417741', 'tt0926084', 'tt1201607']),
  Saga('Middle-earth', [
    (id: 'tt0120737', type: 'movie', name: 'The Lord of the Rings: The Fellowship of the Ring', year: '2001'),
    (id: 'tt0167261', type: 'movie', name: 'The Lord of the Rings: The Two Towers', year: '2002'),
    (id: 'tt0167260', type: 'movie', name: 'The Lord of the Rings: The Return of the King', year: '2003'),
    (id: 'tt0903624', type: 'movie', name: 'The Hobbit: An Unexpected Journey', year: '2012'),
    (id: 'tt1170358', type: 'movie', name: 'The Hobbit: The Desolation of Smaug', year: '2013'),
    (id: 'tt2310332', type: 'movie', name: 'The Hobbit: The Battle of the Five Armies', year: '2014'),
    (id: 'tt7631058', type: 'series', name: 'The Lord of the Rings: The Rings of Power', year: '2022'),
    (id: 'tt14824600', type: 'movie', name: 'The Lord of the Rings: The War of the Rohirrim', year: '2024'),
  ], story: ['tt7631058', 'tt14824600', 'tt0903624', 'tt1170358', 'tt2310332', 'tt0120737', 'tt0167261', 'tt0167260']),
  Saga('Fast & Furious', [
    (id: 'tt0232500', type: 'movie', name: 'The Fast and the Furious', year: '2001'),
    (id: 'tt0322259', type: 'movie', name: '2 Fast 2 Furious', year: '2003'),
    (id: 'tt0463985', type: 'movie', name: 'The Fast and the Furious: Tokyo Drift', year: '2006'),
    (id: 'tt1013752', type: 'movie', name: 'Fast & Furious', year: '2009'),
    (id: 'tt1596343', type: 'movie', name: 'Fast Five', year: '2011'),
    (id: 'tt1905041', type: 'movie', name: 'Fast & Furious 6', year: '2013'),
    (id: 'tt2820852', type: 'movie', name: 'Furious 7', year: '2015'),
    (id: 'tt4630562', type: 'movie', name: 'The Fate of the Furious', year: '2017'),
    (id: 'tt6806448', type: 'movie', name: 'Fast & Furious Presents: Hobbs & Shaw', year: '2019'),
    (id: 'tt5433138', type: 'movie', name: 'F9: The Fast Saga', year: '2021'),
    (id: 'tt5433140', type: 'movie', name: 'Fast X', year: '2023'),
  ], story: ['tt0232500', 'tt0322259', 'tt1013752', 'tt1596343', 'tt1905041', 'tt0463985', 'tt2820852', 'tt4630562', 'tt6806448', 'tt5433138', 'tt5433140']),
  Saga('Mission: Impossible', [
    (id: 'tt0117060', type: 'movie', name: 'Mission: Impossible', year: '1996'),
    (id: 'tt0120755', type: 'movie', name: 'Mission: Impossible II', year: '2000'),
    (id: 'tt0317919', type: 'movie', name: 'Mission: Impossible III', year: '2006'),
    (id: 'tt1229238', type: 'movie', name: 'Mission: Impossible - Ghost Protocol', year: '2011'),
    (id: 'tt2381249', type: 'movie', name: 'Mission: Impossible - Rogue Nation', year: '2015'),
    (id: 'tt4912910', type: 'movie', name: 'Mission: Impossible - Fallout', year: '2018'),
    (id: 'tt9603212', type: 'movie', name: 'Mission: Impossible - Dead Reckoning Part One', year: '2023'),
    (id: 'tt9603208', type: 'movie', name: 'Mission: Impossible - The Final Reckoning', year: '2025'),
  ]),
  Saga('John Wick', [
    (id: 'tt2911666', type: 'movie', name: 'John Wick', year: '2014'),
    (id: 'tt4425200', type: 'movie', name: 'John Wick: Chapter 2', year: '2017'),
    (id: 'tt6146586', type: 'movie', name: 'John Wick: Chapter 3 - Parabellum', year: '2019'),
    (id: 'tt6486762', type: 'series', name: 'The Continental', year: '2023'),
    (id: 'tt10366206', type: 'movie', name: 'John Wick: Chapter 4', year: '2023'),
    (id: 'tt7181546', type: 'movie', name: 'Ballerina', year: '2025'),
  ], story: ['tt6486762', 'tt2911666', 'tt4425200', 'tt6146586', 'tt7181546', 'tt10366206']),
  Saga('Jurassic Park', [
    (id: 'tt0107290', type: 'movie', name: 'Jurassic Park', year: '1993'),
    (id: 'tt0119567', type: 'movie', name: 'The Lost World: Jurassic Park', year: '1997'),
    (id: 'tt0163025', type: 'movie', name: 'Jurassic Park III', year: '2001'),
    (id: 'tt0369610', type: 'movie', name: 'Jurassic World', year: '2015'),
    (id: 'tt4881806', type: 'movie', name: 'Jurassic World: Fallen Kingdom', year: '2018'),
    (id: 'tt8041270', type: 'movie', name: 'Jurassic World: Dominion', year: '2022'),
    (id: 'tt31036941', type: 'movie', name: 'Jurassic World: Rebirth', year: '2025'),
  ]),
  Saga('The Dark Knight trilogy', [
    (id: 'tt0372784', type: 'movie', name: 'Batman Begins', year: '2005'),
    (id: 'tt0468569', type: 'movie', name: 'The Dark Knight', year: '2008'),
    (id: 'tt1345836', type: 'movie', name: 'The Dark Knight Rises', year: '2012'),
  ]),
  Saga('Spider-Man trilogy', [
    (id: 'tt0145487', type: 'movie', name: 'Spider-Man', year: '2002'),
    (id: 'tt0316654', type: 'movie', name: 'Spider-Man 2', year: '2004'),
    (id: 'tt0413300', type: 'movie', name: 'Spider-Man 3', year: '2007'),
  ]),
  Saga('The Amazing Spider-Man', [
    (id: 'tt0948470', type: 'movie', name: 'The Amazing Spider-Man', year: '2012'),
    (id: 'tt1872181', type: 'movie', name: 'The Amazing Spider-Man 2', year: '2014'),
  ]),
  Saga('Transformers', [
    (id: 'tt0418279', type: 'movie', name: 'Transformers', year: '2007'),
    (id: 'tt1055369', type: 'movie', name: 'Transformers: Revenge of the Fallen', year: '2009'),
    (id: 'tt1399103', type: 'movie', name: 'Transformers: Dark of the Moon', year: '2011'),
    (id: 'tt2109248', type: 'movie', name: 'Transformers: Age of Extinction', year: '2014'),
    (id: 'tt3371366', type: 'movie', name: 'Transformers: The Last Knight', year: '2017'),
  ]),
  Saga('Bumblebee and Rise of the Beasts', [
    (id: 'tt4701182', type: 'movie', name: 'Bumblebee', year: '2018'),
    (id: 'tt5090568', type: 'movie', name: 'Transformers: Rise of the Beasts', year: '2023'),
  ]),
  Saga('DC: Man of Steel to Justice League', [
    (id: 'tt0770828', type: 'movie', name: 'Man of Steel', year: '2013'),
    (id: 'tt2975590', type: 'movie', name: 'Batman v Superman: Dawn of Justice', year: '2016'),
    (id: 'tt0451279', type: 'movie', name: 'Wonder Woman', year: '2017'),
    (id: 'tt0974015', type: 'movie', name: 'Justice League', year: '2017'),
  ]),
];
