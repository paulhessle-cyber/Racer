// ════════════════════════════════════════════════════════════════════════════
// FORMINTEL — racecourse locations and weather (Open-Meteo, free, no key)
// Shared by the predictor (index.html), the results app (checker.html) and the
// trainer (horse_racing_trainer.html).
//
// Locations are to about a kilometre, which is plenty: the weather models
// work on 2-10km grids.
// ════════════════════════════════════════════════════════════════════════════
var FI_COURSE_GEO = {
  // Great Britain
  aintree:[53.477,-2.943], ascot:[51.414,-0.675], ayr:[55.457,-4.611], bangor:[52.995,-2.913],
  bath:[51.420,-2.392], beverley:[53.851,-0.463], brighton:[50.836,-0.110], carlisle:[54.870,-2.915],
  cartmel:[54.199,-2.955], catterick:[54.377,-1.632], chelmsford:[51.832,0.493], cheltenham:[51.921,-2.068],
  chepstow:[51.655,-2.685], chester:[53.188,-2.897], doncaster:[53.519,-1.103], epsom:[51.313,-0.255],
  exeter:[50.651,-3.587], fakenham:[52.827,0.854], ffoslas:[51.736,-4.251], fontwell:[50.856,-0.652],
  goodwood:[50.896,-0.754], hamilton:[55.784,-4.045], haydock:[53.481,-2.629], hereford:[52.067,-2.730],
  hexham:[54.954,-2.118], huntingdon:[52.323,-0.232], kelso:[55.610,-2.430], kempton:[51.417,-0.404],
  leicester:[52.601,-1.088], lingfield:[51.174,-0.011], ludlow:[52.394,-2.760], marketrasen:[53.387,-0.328],
  musselburgh:[55.947,-3.053], newbury:[51.397,-1.305], newcastle:[55.032,-1.637], newmarket:[52.240,0.370],
  newtonabbot:[50.537,-3.596], nottingham:[52.948,-1.104], perth:[56.421,-3.444], plumpton:[50.929,-0.061],
  pontefract:[53.693,-1.333], redcar:[54.615,-1.072], ripon:[54.126,-1.505], salisbury:[51.056,-1.855],
  sandown:[51.374,-0.357], sedgefield:[54.651,-1.459], southwell:[53.070,-0.870], stratford:[52.181,-1.728],
  taunton:[50.997,-3.085], thirsk:[54.231,-1.348], towcester:[52.130,-0.990], uttoxeter:[52.897,-1.851],
  warwick:[52.283,-1.594], wetherby:[53.929,-1.367], wincanton:[51.063,-2.409], windsor:[51.487,-0.628],
  wolverhampton:[52.604,-2.137], worcester:[52.198,-2.228], yarmouth:[52.623,1.733], york:[53.943,-1.092],
  // Northern Ireland
  downroyal:[54.485,-6.115], downpatrick:[54.322,-5.728],
  // Ireland
  ballinrobe:[53.638,-9.237], bellewstown:[53.670,-6.322], clonmel:[52.366,-7.673], cork:[52.136,-8.662],
  curragh:[53.163,-6.845], dundalk:[54.023,-6.411], fairyhouse:[53.513,-6.479], galway:[53.299,-8.995],
  gowranpark:[52.628,-7.077], kilbeggan:[53.364,-7.498], killarney:[52.048,-9.492], laytown:[53.680,-6.235],
  leopardstown:[53.267,-6.196], limerick:[52.591,-8.711], listowel:[52.443,-9.488], naas:[53.214,-6.657],
  navan:[53.669,-6.675], punchestown:[53.195,-6.625], roscommon:[53.629,-8.198], sligo:[54.266,-8.450],
  thurles:[52.679,-7.827], tipperary:[52.481,-8.202], tralee:[52.276,-9.684], tramore:[52.159,-7.132],
  wexford:[52.341,-6.489]
};
var FI_COURSE_ALIAS = {
  bangorondee:'bangor', chelmsfordcity:'chelmsford', epsomdowns:'epsom', greatyarmouth:'yarmouth',
  stratfordonavon:'stratford', stratforduponavon:'stratford', thecurragh:'curragh', gowran:'gowranpark',
  newtonabbotracecourse:'newtonabbot', limerickjunction:'tipperary', mallow:'cork', royalascot:'ascot',
  gloriousgoodwood:'goodwood', cheltenhamfestival:'cheltenham'
};
// "Kempton (AW)" / "Gowran Park (IRE)" / "Bangor-on-Dee" -> "kempton" / "gowranpark" / "bangorondee"
function fiCourseKey(name) {
  return String(name || '').toLowerCase().replace(/\([^)]*\)/g, '').replace(/[^a-z]/g, '');
}
function fiCourseGeo(name) {
  var k = fiCourseKey(name);
  if (!k) return null;
  k = FI_COURSE_ALIAS[k] || k;
  if (FI_COURSE_GEO[k]) return FI_COURSE_GEO[k];
  for (var c in FI_COURSE_GEO) {
    if (k.indexOf(c) === 0 || (c.length >= 5 && c.indexOf(k) === 0 && k.length >= 4)) return FI_COURSE_GEO[c];
  }
  return null;
}

// ── Country and race type (shared by both apps) ─────────────────────────────
// Courses outside England by country; anything not listed is English.
// Northern Ireland races under the Irish authority but is kept separate.
var FI_COUNTRY = {};
(function () {
  var add = function (list, c) { list.split(' ').forEach(function (n) { FI_COUNTRY[n] = c; }); };
  add('ayr hamilton kelso musselburgh perth', 'sco');
  add('bangor bangorondee chepstow ffoslas', 'wal');
  add('downroyal downpatrick', 'ni');
  add('ballinrobe bellewstown clonmel cork curragh dundalk fairyhouse galway gowranpark kilbeggan killarney laytown ' +
      'leopardstown limerick listowel naas navan punchestown roscommon sligo thurles tipperary tralee tramore wexford', 'ire');
})();
function fiCourseCountry(name) {
  var k = fiCourseKey(name);
  return FI_COUNTRY[FI_COURSE_ALIAS[k] || k] || 'eng';
}
// British courses that only race over jumps, or only on the flat
var FI_JUMPS_ONLY = {}, FI_FLAT_ONLY = {}, FI_AW_ONLY = {};
('aintree bangor cartmel cheltenham exeter fakenham fontwell hereford hexham huntingdon kelso ludlow marketrasen ' +
 'newtonabbot perth plumpton sedgefield stratford taunton towcester uttoxeter warwick wetherby wincanton worcester')
  .split(' ').forEach(function (n) { FI_JUMPS_ONLY[n] = 1; });
('bath beverley brighton chester epsom goodwood hamilton newmarket nottingham pontefract redcar ripon salisbury ' +
 'thirsk windsor yarmouth york wolverhampton chelmsford dundalk laytown')
  .split(' ').forEach(function (n) { FI_FLAT_ONLY[n] = 1; });
'wolverhampton chelmsford dundalk'.split(' ').forEach(function (n) { FI_AW_ONLY[n] = 1; });
// "2m4½f" / "2m 4f" / "7f" -> furlongs
function fiFurlongs(d) {
  var s = String(d || '').toLowerCase().replace(/½/g, '.5').replace(/\s+/g, '');
  var m = s.match(/^(?:(\d+)m)?(?:(\d+(?:\.\d+)?)f)?/);
  return m ? (parseInt(m[1] || 0, 10) * 8 + parseFloat(m[2] || 0)) : 0;
}
// 'jumps' | 'aw' | 'turf' for a race { title, course, going, dist, surface? }.
// The race name decides when there is one ("2m4f Hcap Chs", "7f Hcap"),
// then a jumps-only course, then the going and the trip.
function fiRaceType(race) {
  race = race || {};
  var t = String(race.title || '').toLowerCase();
  if (race.surface === 'jumps' || /\b(hrd|hurdle|chs|chase|steeplechase|nhf|inhf|bumper|national hunt|nh flat)\b/.test(t)) return 'jumps';
  var k = fiCourseKey(race.course); k = FI_COURSE_ALIAS[k] || k;
  if (FI_JUMPS_ONLY[k]) return 'jumps';     // whatever going was recorded
  var g = String(race.going || '').toLowerCase().trim();
  if (race.surface === 'aw' || /^(standard|slow|fast)/.test(g) || /\(\s*a\.?\s*w\.?\s*\)/i.test(race.course || '') || FI_AW_ONLY[k]) return 'aw';
  if (!t && !FI_FLAT_ONLY[k] && fiFurlongs(race.dist) >= 16) return 'jumps';
  return 'turf';
}

// ── The Sweet Spot rule (set 5 Nov 2026) ────────────────────────────────────
// Formintel's top pick at decimal odds 2.0-3.99 (evens to just under 3/1) in
// a British flat or all-weather race. On the 30 Sep - 5 Nov log: 309 bets,
// 41% won at average odds of 2.95, +16.7% at the logged prices. It was picked
// from about 180 rules tested on those races, so it could partly be luck: the
// results app tracks it from 6 Nov, which is the real test.
var FI_SWEET = { min: 2.0, max: 4.0, setOn: '2026-11-05', testFrom: '2026-11-06' };
function fiSweetRace(race) {
  var c = fiCourseCountry(race && race.course);
  return c !== 'ire' && c !== 'ni' && fiRaceType(race) !== 'jumps';
}
function fiSweetSpot(race, odds) {
  return odds >= FI_SWEET.min && odds < FI_SWEET.max && fiSweetRace(race);
}

// ── Place chances and each-way bets (22 Dec 2026) ───────────────────────────
// Shared by both apps. Fitted and checked on 1,774 complete British and Irish
// races (28 Sep - 12 Dec 2026, starting prices): horses given a 55% chance of
// placing placed 55% of the time, 31% placed 32%, 15% placed 15%. The formula
// the app used before spread the places evenly over the field, so it gave
// 17-34 shots 22% (they placed 15%) and 2.0-3.0 shots 51% (they placed 68%).
function fiIsHandicap(title) { return /\bh'?cap\b|handicap|nursery/i.test(String(title || '')); }

// Bookmakers' standard each-way terms: places paid, and the share of the odds
// (frac 5 = a fifth). Four places are for handicaps of 16 or more only.
function fiPlaceTerms(n, hcap) {
  if (!(n >= 5)) return { places: 1, frac: 1 };        // win only
  if (n < 8) return { places: 2, frac: 4 };
  if (hcap && n >= 16) return { places: 4, frac: 4 };
  if (hcap && n >= 12) return { places: 3, frac: 4 };
  return { places: 3, frac: 5 };
}

// Win chances from prices with the margin taken off by the power method (k
// such that the chances add up to 1); null unless every runner has a price.
function fiFairChances(odds) {
  if (!odds || odds.length < 2) return null;
  for (var i = 0; i < odds.length; i++) if (!(odds[i] > 1)) return null;
  var lo = 0.2, hi = 5, k = 1, it, s;
  for (it = 0; it < 60; it++) {
    k = (lo + hi) / 2; s = 0;
    for (i = 0; i < odds.length; i++) s += Math.pow(1 / odds[i], k);
    if (s > 1) lo = k; else hi = k;
  }
  var p = odds.map(function (o) { return Math.pow(1 / o, k); });
  s = p.reduce(function (a, b) { return a + b; }, 0);
  return p.map(function (x) { return x / s; });
}

// Each runner's chance of finishing in the first `places`, from every
// runner's win chance: work down the places, each one going to the horses
// left in proportion to their win chances (Harville), with the chances evened
// out more for each place down. Without that evening-out favourites place too
// often on paper: a beaten favourite has often run no race at all.
var FI_PLACE_POW = [1, 0.80, 0.62, 0.52];
var FI_PLACE_MAX = 0.97;   // horses fall, or run no race: those given 94%+ placed 93% of the time
function _fiPlaceTables(win) {
  var P = FI_PLACE_POW.map(function (e) { return win.map(function (p) { return Math.pow(Math.max(p || 0, 1e-6), e); }); });
  return { P: P, T: P.map(function (a) { return a.reduce(function (x, y) { return x + y; }, 0); }) };
}
function fiPlaceChances(win, places) {
  var n = win.length, k = Math.min(places || 1, 4, n);
  if (k >= n) return win.map(function () { return 1; });
  var t = _fiPlaceTables(win), P = t.P, T = t.T;
  var out = P[0].map(function (p) { return p / T[0]; }), first = out.slice(), a, b, c, d;
  if (k < 2) return out;
  for (a = 0; a < n; a++) {
    for (b = 0; b < n; b++) {
      if (b === a) continue;
      var pb = first[a] * P[1][b] / (T[1] - P[1][a]);
      out[b] += pb;
      if (k < 3) continue;
      for (c = 0; c < n; c++) {
        if (c === a || c === b) continue;
        var pc = pb * P[2][c] / (T[2] - P[2][a] - P[2][b]);
        out[c] += pc;
        if (k < 4) continue;
        for (d = 0; d < n; d++) {
          if (d === a || d === b || d === c) continue;
          out[d] += pc * P[3][d] / (T[3] - P[3][a] - P[3][b] - P[3][c]);
        }
      }
    }
  }
  return out.map(function (x) { return Math.min(FI_PLACE_MAX, x); });
}
// The chance that at least one of the runners at `idxs` places
function fiPlaceAny(win, places, idxs) {
  var n = win.length, k = Math.min(places || 1, 4, n), skip = {};
  idxs.forEach(function (i) { skip[i] = 1; });
  if (k >= n || n - Object.keys(skip).length < k) return 1;
  var t = _fiPlaceTables(win);
  function none(depth, used, prob) {                  // every place goes to one of the others
    if (depth === k) return prob;
    var left = t.T[depth], s = 0, i;
    used.forEach(function (u) { left -= t.P[depth][u]; });
    for (i = 0; i < n; i++) if (!skip[i] && used.indexOf(i) < 0) s += none(depth + 1, used.concat(i), prob * t.P[depth][i] / left);
    return s;
  }
  return Math.min(0.99, 1 - none(0, [], 1));
}

// The lowest price at which an each-way bet breaks even: p and P are the
// chances of winning and of placing
function fiEachWayFrom(p, P, frac) { return (2 - P * (1 - 1 / frac)) / (p + P / frac); }
// What £1 each way (£2) returns per £1 on average at price o
function fiEachWayValue(p, P, frac, o) { return (p * o + P * (1 + (o - 1) / frac)) / 2; }

// Roughly what a bookmaker's starting price would be for each runner, from the
// win chances: the chances evened out until they add up to 100% plus 2% a
// runner, as SPs did on the same 1,774 races (half the real SPs were within 2%
// of this, nine in ten within 7%). The margin falls hardest on bigger prices
// and on races with a dominant favourite: SPs averaged 91% of the fair price
// at 2.0-3.0, 84% at 5.0-8.0 and 80% at 8.0-13.0.
var FI_BOOK_MARGIN = 0.0204;
function fiBookPrices(win) {
  var total = 1 + FI_BOOK_MARGIN * win.length, lo = 0.3, hi = 1, e = 1, it, s, i;
  for (it = 0; it < 50; it++) {
    e = (lo + hi) / 2; s = 0;
    for (i = 0; i < win.length; i++) s += Math.pow(win[i], e);
    if (s > total) lo = e; else hi = e;
  }
  return win.map(function (p) { return Math.max(1.01, Math.pow(p, -e)); });
}

// ── The each-way rule (set 22 Dec 2026) ─────────────────────────────────────
// A bookmaker's place terms are fixed by the number of runners, not by how
// open the race is, so where one or two horses dominate, the place half of an
// each-way bet on another fancied one can be worth more than it costs. Taken
// here: runners at 2.5-16.0 in a fully priced race of 5 or more whose each-way
// bet breaks even at a price a bookmaker might really offer: no more than 10%
// over its usual price (fiBookPrices), and 95% or less of Betfair's.
// On the 1,774 races that was 255 runners, 3 or 4 a day: 68% placed (66%
// expected). They returned +1% at SP (the sums expected -5%), +5% at 5% over
// SP and +8% at 10% over (+2% expected), give or take 14. So it only pays at
// the break-even price or bigger, which means an early price that beats the
// SP. (The results file doesn't say which races were handicaps, so that test
// had 3 places at a fifth throughout; the bigger terms in handicaps of 12 or
// more bring in a few more.)
var FI_EW = { min: 2.5, max: 16, cut: 0.95, over: 1.10, setOn: '2026-12-22', testFrom: '2026-12-22' };
// runners: [{ name, odds }]; returns one row per runner that qualifies:
// { i, name, odds, p, P, from (break-even price), book (a bookmaker's likely
// price), places, frac, edgeField }
// edgeField: one runner fewer would mean fewer places (or a win-only race)
// all: every runner, whether it qualifies or not; ownTerms: { places, frac }
// when the bookmaker's terms aren't the standard ones
function fiEachWayPicks(runners, title, all, ownTerms) {
  var n = (runners || []).length, terms = ownTerms || fiPlaceTerms(n, fiIsHandicap(title));
  if (terms.places < 2) return [];
  var win = fiFairChances(runners.map(function (r) { return +r.odds || 0; }));
  if (!win) return [];
  var pl = fiPlaceChances(win, terms.places), bk = fiBookPrices(win), fewer = fiPlaceTerms(n - 1, fiIsHandicap(title));
  return runners.map(function (r, i) {
    return { i: i, name: r.name, odds: +r.odds, p: win[i], P: pl[i], from: fiEachWayFrom(win[i], pl[i], terms.frac), book: bk[i],
             places: terms.places, frac: terms.frac, edgeField: fewer.places < terms.places, runners: n };
  }).filter(function (x) {
    return all || (x.odds >= FI_EW.min && x.odds <= FI_EW.max && x.from <= FI_EW.cut * x.odds && x.from <= FI_EW.over * x.book);
  });
}

// ── The Clerk's list (set 30 Dec 2026) ──────────────────────────────────────
// Horses at 10/1 or bigger with at least a 33% chance of a place. It began as
// big handicaps, for the four places. In five years of British and Irish
// results horses at 10/1 to 20/1 placed 23% of the time in those, whatever
// their form, weight or going record. The same prices place far more often in
// smaller races with a strong favourite, with three places paid: the favourite
// takes one, and few of the others are serious rivals for the rest. The place
// chances above pick those races out by themselves. On all 41,913 races of 8
// or more runners from 22 Dec 2021 to 21 Dec 2026 it lists 1,169 at an SP of
// 10/1 or bigger, nearly five a week: 40.2% placed, and between 38% and 42% in
// every full year. Each way at SP they returned -5%, give or take 10, so it
// finds places, not a proven profit.
//   price: a bookmaker's usual price (fiBookPrices) that rounds to 10/1. Betfair
//          is far bigger on these: 10/1 there is about 7/1 with a bookmaker
//   sp:    10/1 itself, for results, where the SP is a bookmaker's price
//   near:  the closest ones, for a day with none. (Show chances rounded down, so
//          a horse just short of 33% doesn't read as 33%.)
var FI_CLERK = { price: 10.5, sp: 11, chance: 0.33, near: 0.28, setOn: '2026-12-30', testFrom: '2026-12-31' };
// Rows as fiEachWayPicks gives, plus price (the one tested) and pick (false =
// only close). sp: the odds are starting prices.
function fiClerkPicks(runners, title, sp) {
  var book = (runners || []).reduce(function (t, r) { return t + (r.odds > 1 ? 1 / r.odds : 0); }, 0);
  // Starting prices come to over 100%, unless a fancied horse was withdrawn too
  // late for a new market (112 of those races): then the rest are too big for
  // their real chances. An early, unformed Betfair market is the other way
  // round, with every horse far too short.
  if (sp ? book < 1 : book < 0.8 || book > 1.4) return [];
  return fiEachWayPicks(runners, title, true).filter(function (x) {
    x.price = sp ? x.odds : x.book;
    x.pick = x.P >= FI_CLERK.chance;
    return x.places >= 3 && x.price >= (sp ? FI_CLERK.sp : FI_CLERK.price) && x.P >= FI_CLERK.near;
  });
}

// WMO weather codes (what Open-Meteo returns) -> icon + words
function fiWxCode(code) {
  var c = +code;
  if (c === 0) return { icon:'☀️', label:'Sunny' };
  if (c === 1) return { icon:'🌤️', label:'Mostly sunny' };
  if (c === 2) return { icon:'⛅', label:'Partly cloudy' };
  if (c === 3) return { icon:'☁️', label:'Cloudy' };
  if (c === 45 || c === 48) return { icon:'🌫️', label:'Fog' };
  if (c >= 51 && c <= 57) return { icon:'🌦️', label:'Drizzle' };
  if (c === 61) return { icon:'🌧️', label:'Light rain' };
  if (c === 63) return { icon:'🌧️', label:'Rain' };
  if (c === 65) return { icon:'🌧️', label:'Heavy rain' };
  if (c === 66 || c === 67) return { icon:'🌧️', label:'Freezing rain' };
  if (c >= 71 && c <= 77) return { icon:'🌨️', label:'Snow' };
  if (c === 80) return { icon:'🌦️', label:'Light showers' };
  if (c === 81) return { icon:'🌧️', label:'Showers' };
  if (c === 82) return { icon:'🌧️', label:'Heavy showers' };
  if (c === 85 || c === 86) return { icon:'🌨️', label:'Snow showers' };
  if (c >= 95) return { icon:'⛈️', label:'Thunderstorms' };
  return { icon:'🌡️', label:'—' };
}
function fiCompass(deg) {
  if (deg == null || isNaN(deg)) return '';
  return ['N','NNE','NE','ENE','E','ESE','SE','SSE','S','SSW','SW','WSW','W','WNW','NW','NNW'][Math.round(((+deg % 360) + 360) % 360 / 22.5) % 16];
}
function fiRound1(x) { return Math.round((+x || 0) * 10) / 10; }

// ── Fetching ─────────────────────────────────────────────────────────────────
var FI_WX_VARS = 'temperature_2m,precipitation,precipitation_probability,weather_code,wind_speed_10m,wind_gusts_10m,wind_direction_10m';
var FI_WX_HIST_VARS = 'temperature_2m,precipitation,weather_code,wind_speed_10m,wind_gusts_10m,wind_direction_10m';
function fiFetchJSON(url, ms) {
  var ctl = (typeof AbortController !== 'undefined') ? new AbortController() : null;
  var timer = ctl ? setTimeout(function(){ try { ctl.abort(); } catch(e){} }, ms || 15000) : null;
  return fetch(url, ctl ? { signal: ctl.signal } : {})
    .then(function(r){ if (!r.ok) throw new Error('weather service returned ' + r.status); return r.json(); })
    .then(function(j){ if (timer) clearTimeout(timer); if (j && j.error) throw new Error(j.reason || 'weather error'); return j; },
          function(e){ if (timer) clearTimeout(timer); throw e; });
}
// Compact the hourly block: { time:[...], tp, p, pp, c, w, g, d }
function fiPackHourly(h) {
  if (!h || !h.time) return null;
  return { time: h.time, tp: h.temperature_2m || [], p: h.precipitation || [], pp: h.precipitation_probability || [],
           c: h.weather_code || [], w: h.wind_speed_10m || [], g: h.wind_gusts_10m || [], d: h.wind_direction_10m || [] };
}

// Today's forecast for a course (yesterday + today + tomorrow, hourly, mph).
// Cached for 30 minutes in memory and in a per-day localStorage key.
var _fiWxMem = {}, _fiWxPending = {};
function fiWxDay() { return new Date().toISOString().slice(0, 10); }
function fiWxForecast(course) {
  var geo = fiCourseGeo(course);
  if (!geo) return Promise.resolve(null);
  var key = fiCourseKey(course), now = Date.now(), lsKey = 'rp_wx_' + fiWxDay() + '_' + key;
  var mem = _fiWxMem[key];
  if (mem && now - mem.t < 30 * 60000) return Promise.resolve(mem.h);
  if (!mem) {
    try { var st = JSON.parse(localStorage.getItem(lsKey) || 'null'); if (st && st.h && now - st.t < 30 * 60000) { _fiWxMem[key] = st; return Promise.resolve(st.h); } } catch(e) {}
  }
  if (_fiWxPending[key]) return _fiWxPending[key];
  var url = 'https://api.open-meteo.com/v1/forecast?latitude=' + geo[0] + '&longitude=' + geo[1]
    + '&hourly=' + FI_WX_VARS + '&past_days=1&forecast_days=2&timezone=Europe%2FLondon&wind_speed_unit=mph';
  _fiWxPending[key] = fiFetchJSON(url, 12000).then(function(j){
    var h = fiPackHourly(j && j.hourly);
    delete _fiWxPending[key];
    if (!h) return mem ? mem.h : null;
    var rec = { t: Date.now(), h: h };
    _fiWxMem[key] = rec;
    try { localStorage.setItem(lsKey, JSON.stringify(rec)); } catch(e) {}
    return h;
  }, function(){ delete _fiWxPending[key]; return mem ? mem.h : null; });
  return _fiWxPending[key];
}

// Past weather for a course over a date range: the archive (ERA5) for days
// more than 6 days back, the forecast service's recent past for the rest.
function fiAddDays(iso, n) { var d = new Date(iso + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); }
// Merge two hourly blocks by time. The archive can hold blanks for its last
// few days, so a blank is filled from the other block when it has a value.
function fiMergeHourly(a, b) {
  if (!a) return b; if (!b) return a;
  var KEYS = ['tp','p','pp','c','w','g','d'];
  var at = {}, out = { time: [], tp: [], p: [], pp: [], c: [], w: [], g: [], d: [] };
  [a, b].forEach(function(h){
    h.time.forEach(function(t, i){
      var j = at[t];
      if (j === undefined) {
        at[t] = out.time.length; out.time.push(t);
        KEYS.forEach(function(k){ out[k].push(h[k] && h[k][i] != null ? h[k][i] : null); });
      } else {
        KEYS.forEach(function(k){ if (out[k][j] == null && h[k] && h[k][i] != null) out[k][j] = h[k][i]; });
      }
    });
  });
  // keep it in time order (the archive and forecast ranges overlap)
  var order = out.time.map(function(t, i){ return i; }).sort(function(x, y){ return out.time[x] < out.time[y] ? -1 : out.time[x] > out.time[y] ? 1 : 0; });
  var sorted = {}; ['time'].concat(KEYS).forEach(function(k){ sorted[k] = order.map(function(i){ return out[k][i]; }); });
  return sorted;
}
function fiWxHistory(course, fromISO, toISO) {
  var geo = fiCourseGeo(course);
  if (!geo) return Promise.resolve(null);
  var today = fiWxDay(), split = fiAddDays(today, -6);
  var calls = [];
  if (fromISO <= split) {
    var archEnd = toISO < split ? toISO : split;
    calls.push(fiFetchJSON('https://archive-api.open-meteo.com/v1/archive?latitude=' + geo[0] + '&longitude=' + geo[1]
      + '&start_date=' + fromISO + '&end_date=' + archEnd + '&hourly=' + FI_WX_HIST_VARS
      + '&timezone=Europe%2FLondon&wind_speed_unit=mph', 30000).then(function(j){ return fiPackHourly(j && j.hourly); }));
  }
  if (toISO > split) {
    calls.push(fiFetchJSON('https://api.open-meteo.com/v1/forecast?latitude=' + geo[0] + '&longitude=' + geo[1]
      + '&hourly=' + FI_WX_VARS + '&past_days=8&forecast_days=1&timezone=Europe%2FLondon&wind_speed_unit=mph', 20000)
      .then(function(j){ return fiPackHourly(j && j.hourly); }));
  }
  return Promise.all(calls.map(function(p){ return p.catch(function(){ return null; }); }))
    .then(function(parts){ var h = null; parts.forEach(function(x){ h = fiMergeHourly(h, x); }); return h; });
}

// ── Reading the hourly block for a race ─────────────────────────────────────
// Open-Meteo's hourly precipitation is the total for the hour BEFORE the
// stamp, so the 15:00 value covers 14:00-15:00.
function fiHourIndex(h, dateISO, hh) {
  var t = dateISO + 'T' + (hh < 10 ? '0' : '') + hh + ':00';
  return h.time.indexOf(t);
}
// Weather for a race: at the off, in the hour of the off, and the rain that
// fell from 7am to the off (after the morning going declaration) and in the
// 24 hours before that.
function fiWxAt(h, dateISO, hhmm) {
  if (!h || !h.time || !dateISO || !hhmm) return null;
  var m = String(hhmm).match(/^(\d{1,2}):(\d{2})/);
  if (!m) return null;
  var hr = +m[1], mn = +m[2];
  var near = fiHourIndex(h, dateISO, mn >= 30 ? Math.min(hr + 1, 23) : hr);
  var hourEnd = fiHourIndex(h, dateISO, Math.min(hr + 1, 23));
  var i7 = fiHourIndex(h, dateISO, 7);
  if (near < 0 || i7 < 0) return null;
  var floorIdx = fiHourIndex(h, dateISO, hr);
  var since7 = 0, prev24 = 0, i;
  for (i = i7 + 1; i <= floorIdx && i < h.time.length; i++) since7 += +h.p[i] || 0;
  for (i = Math.max(0, i7 - 23); i <= i7; i++) prev24 += +h.p[i] || 0;
  var info = fiWxCode(h.c[near]);
  return {
    code: h.c[near], icon: info.icon, label: info.label,
    temp: h.tp[near] != null ? Math.round(h.tp[near]) : null,
    rainHour: hourEnd > -1 ? fiRound1(h.p[hourEnd]) : 0,
    rainProb: (h.pp && hourEnd > -1 && h.pp[hourEnd] != null) ? Math.round(h.pp[hourEnd]) : null,
    wind: h.w[near] != null ? Math.round(h.w[near]) : null,
    gust: h.g[near] != null ? Math.round(h.g[near]) : null,
    dir: fiCompass(h.d[near]),
    rainSince7: fiRound1(since7),
    rainPrev24: fiRound1(prev24),
    future: hourEnd > -1 && h.time[hourEnd].slice(0, 13) > fiUkHourStamp()
  };
}
// "2026-10-19T14" in UK time ('sv-SE' formats as "2026-10-19 14:05:00")
function fiUkHourStamp() {
  try { return new Date().toLocaleString('sv-SE', { timeZone: 'Europe/London' }).replace(' ', 'T').slice(0, 13); }
  catch(e) { return new Date().toISOString().slice(0, 13); }
}
// Bands used by the results Weather tab and the trainer report
function fiRainBand(mm) { return mm >= 5 ? 'wet' : mm >= 0.5 ? 'some' : 'dry'; }
function fiWindBand(gust) { return gust == null ? '' : gust >= 35 ? 'windy' : gust >= 22 ? 'breezy' : 'calm'; }
