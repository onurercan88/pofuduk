// Cup matches kept by hand: the Odds API lists neither the Turkish Cup nor the Super Cup, so without these rows the apps
// call a league match "the next one" while a cup match comes first (owner, 2026-12-28: Fenerbahçe).
//
// - A row is written as the federation (tff.org) publishes it: day and kick-off in Turkish time, the home side first.
// - A ground is named only when the match is not played at the home side's own ground, by its name in the club catalog:
//   the apps find the place there, and then call neither side "home".
// - They are looked at when /next is asked, not stored: a change is live with the deploy, no refresh is needed. Played
//   matches are passed over by themselves; take the old rows out with the next edit.
// - When FIXTURES_ICS goes on, take the Türkiye Kupası rows out (fixtur.es has that cup; it has no Süper Kupa).
// test/hand-kept.test.js checks every row against the catalog.

import { formatInstant, parseInstant } from "./dates.js";

/** The clubs of the rows: catalog name -> catalog id. */
export const CLUB_IDS = Object.freeze({
  "Alanyaspor": "Q1636019",
  "Amed SFK": "Q1231804",
  "Beşiktaş": "Q172567",
  "Çaykur Rizespor": "Q272712",
  "Çorum FK": "Q19613395",
  "Erzurumspor FK": "Q2426819",
  "Fenerbahçe": "Q6601875",
  "Galatasaray": "Q495299",
  "Gaziantep FK": "Q824850",
  "Gençlerbirliği": "Q641373",
  "İstanbul Başakşehir": "Q857938",
  "Kasımpaşa": "Q138230",
  "Kocaelispor": "Q513237",
  "Konyaspor": "Q513840",
  "Samsunspor": "Q430107",
  "Trabzonspor": "Q192641",
});

const SUPER_CUP = "Süper Kupa";
const TURKISH_CUP = "Türkiye Kupası";

/** [competition, day, Turkish time, home, away, ground when it is not the home side's] */
const ROWS = [
  // tff.org pageID=267 ftxtID=52116 (2026-12-07), neutral grounds. The final is on 2027-01-09 at 20:30 in "Antalya
  // Stadyumu", between the winners: add it when both are known (evening of 5 January).
  [SUPER_CUP, "2027-01-04", "20:30", "Galatasaray", "Konyaspor", "Yeni Adana Stadyumu"],
  [SUPER_CUP, "2027-01-05", "20:30", "Trabzonspor", "Fenerbahçe", "Gürsel Aksel Stadyumu"],
  // tff.org pageID=267 ftxtID=52272 (2026-12-28), last 16, one match each. Next round: 9-11 February.
  [TURKISH_CUP, "2027-01-12", "15:30", "Konyaspor", "Erzurumspor FK"],
  [TURKISH_CUP, "2027-01-12", "18:00", "Amed SFK", "Samsunspor"],
  [TURKISH_CUP, "2027-01-12", "20:30", "Gaziantep FK", "Galatasaray"],
  [TURKISH_CUP, "2027-01-13", "15:30", "Gençlerbirliği", "İstanbul Başakşehir"],
  [TURKISH_CUP, "2027-01-13", "18:00", "Çorum FK", "Trabzonspor"],
  [TURKISH_CUP, "2027-01-13", "20:30", "Fenerbahçe", "Kocaelispor"],
  [TURKISH_CUP, "2027-01-14", "17:00", "Çaykur Rizespor", "Alanyaspor"],
  [TURKISH_CUP, "2027-01-14", "20:30", "Kasımpaşa", "Beşiktaş"],
];

/** The rows in the shape of a stored match (state.js). Turkey is on UTC+3 all year. */
export const HAND_KEPT = ROWS.map(([competition, day, time, home, away, ground = null]) => Object.freeze({
  id: `hand:${day}:${CLUB_IDS[home]}-${CLUB_IDS[away]}`,
  competition,
  uefa: false,
  home,
  away,
  kickoffUtc: formatInstant(parseInstant(`${day}T${time}:00+03:00`)),
  dateOnly: null,
  venueName: ground,
  finished: false,
  homeId: CLUB_IDS[home],
  awayId: CLUB_IDS[away],
}));
