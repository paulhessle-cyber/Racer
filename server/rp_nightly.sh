#!/bin/bash
# Formintel nightly scrape v2.1 (29 Dec 2026). Runs on the DROPLET, from cron at 06:15.
#
# Each night it
#   1. scrapes yesterday's GB and Irish results, plus any of the last 7 days
#      that are missing, so a failed night fills itself in the next day
#   2. goes back for the ratings. RPR and Topspeed come out one to four days
#      after a race, so the morning after there are hardly any. Any day from
#      4 to 10 days old with under 80% of its finishers rated is scraped again.
#   3. works through any older days it has been asked for (--days), one or two a
#      night, newest first, until they're done
#
# Racing Post blocked this droplet on 1 October 2026 during a long catch-up.
# So steps 2 and 3 go at half the speed of step 1, stop after about 80 races
# between them, and give up at the first sign of a block. A day is redone in a
# second copy of the scraper (~/rp_ratings), and the real file is only replaced
# if the new one came back whole and better rated. The first version is kept in
# ~/rp_first_scrape.
#
#   ~/rp_nightly.sh                               the nightly run (all three steps)
#   ~/rp_nightly.sh --check                       show the ratings each recent day has (no scraping)
#   ~/rp_nightly.sh --days 2026-10-22 2026-10-23  older days for the nightly run to go back for
#   ~/rp_nightly.sh --ratings                     steps 2 and 3 now, without waiting for tonight
#   bash rp_nightly.sh --install                  put this version in place of the old one
#
# Results: ~/rpscrape-community/data/region/{gb,ire}/all/YYYY_MM_DD.csv
# Log:     ~/rp_nightly.log
# The PC collects the results with:  python weekly_update.py --pull --max-age-years 5

VERSION="v2.1"
ROOT=${FI_HOME:-/root}                 # FI_HOME and FI_TODAY are only for testing
TODAY=${FI_TODAY:-$(date +%F)}
RP=$ROOT/rpscrape-community
PY=$RP/.venv/bin/python
LOG=$ROOT/rp_nightly.log
COPY=$ROOT/rp_ratings
KEEP=$ROOT/rp_first_scrape
STATE=$COPY/state
DAYS=$STATE/days                       # the older days asked for, one to a line

RATED=80          # a day is done once this % of its finishers have an RPR
FIRST=4           # days old before going back: nearly all ratings are out by then
LAST=10           # days old when the nightly run stops trying
MAX_RACES=80      # start no more days in one run after this many races
MAX_TRIES=4       # times to redo any one day
export PYTHONUNBUFFERED=1

log()  { echo "$(date '+%F %T') $*" >> "$LOG"; if [ -t 1 ]; then echo "$*"; fi; }
rows() { if [ -f "$1" ]; then echo $(( $(wc -l < "$1") - 1 )); else echo 0; fi; }
day()  { date -d "$TODAY $1 days ago" "+$2"; }
live() { echo "$RP/data/region/$1/all/$2.csv"; }
said() { cat "$STATE/$1" 2>/dev/null; }
days_ago() { echo $(( ($(date -u -d "$TODAY" +%s) - $(date -u -d "$1" +%s)) / 86400 )); }

# % of finishers with an RPR, races, runners. (No value in these files has a comma in it.)
rated() {
  [ -f "$1" ] || { echo "0 0 0"; return; }
  awk -F, '
    NR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; next }
    { runners++; if (!(($col["race_id"]) in seen)) { seen[$col["race_id"]] = 1; races++ } }
    $col["pos"] ~ /^[0-9]+$/ { fin++; if ($col["rpr"] ~ /^[0-9]+$/) got++ }
    END { printf "%d %d %d\n", (fin ? 100 * got / fin : 0), races, runners }' "$1"
}

# One day from Racing Post: 0 = worked, 2 = we are being blocked, 1 = anything else.
# The "n" answers rpscrape's "Update available?", which would crash a run with no keyboard.
scrape() {   # scraper folder, YYYY/MM/DD, region, [--clean]
  local out="$STATE/last_output" rc
  ( cd "$1/scripts" && timeout 5400 "$PY" rpscrape.py -d "$2" -r "$3" ${4:+"$4"} ) <<< n > "$out" 2>&1
  rc=$?
  cat "$out" >> "$LOG.detail"
  if grep -q "Update available" "$out"; then echo "$TODAY" > "$STATE/update"; fi
  if grep -q "^Failed to" "$out"; then return 1; fi          # the day's list of races didn't load
  if [ $rc -eq 0 ]; then return 0; fi
  if grep -q "blocked (status" "$out"; then echo "$TODAY" > "$STATE/blocked"; return 2; fi
  return 1
}

# ── Step 1: new results ─────────────────────────────────────────────────────
new_results() {
  local back d f r out half extra rc n
  for back in 7 6 5 4 3 2 1; do
    d=$(day $back %Y/%m/%d); f=$(day $back %Y_%m_%d)
    for r in gb ire; do
      out=$(live $r "$f"); half="$STATE/half.$r.$f"
      if [ "$(rows "$out")" -gt 0 ] && [ ! -f "$half" ]; then continue; fi     # already have this day
      extra=""
      if [ -f "$out" ] && [ ! -f "$half" ]; then rm -f "$out"; extra="--clean"; fi   # empty file: start that day fresh
      scrape "$RP" "$d" $r $extra; rc=$?
      n=$(rows "$out")
      if [ $rc -eq 0 ]; then rm -f "$half"; log "$d $r: $n rows"; continue; fi
      if [ "$n" -gt 0 ]; then touch "$half"; fi                                # stopped part-way: carry on from there
      if [ $rc -eq 2 ]; then log "$d $r: BLOCKED by Racing Post, $n rows saved - stopping until tomorrow"; return 2; fi
      log "$d $r: FAILED, $n rows saved - will retry tomorrow"
    done
  done
}

# ── Steps 2 and 3: go back for the ratings ──────────────────────────────────
# Does this day still want doing? Also sets pct, races, n, when and times.
wants() {   # region, file name
  if [ -f "$STATE/none.$1.$2" ]; then return 1; fi
  read -r pct races n < <(rated "$(live "$1" "$2")")
  if [ "$n" -gt 0 ] && [ "$pct" -ge $RATED ]; then return 1; fi
  read -r when times <<< "$(said "tried.$1.$2")"
  [ "${times:-0}" -lt $MAX_TRIES ]
}

# The older days still to do, as how many days ago they were, newest first
older() {
  local d r pct races n when times
  for d in $(sort -ru "$DAYS" 2>/dev/null); do
    for r in gb ire; do
      if wants $r "${d//-/_}"; then days_ago "$d"; break; fi
    done
  done
}

# A fresh second copy each time, so it always matches the real scraper, but slower
copy_scraper() {
  local x set="$COPY/settings/user_settings.toml"
  for x in scripts settings courses; do
    rm -rf "${COPY:?}/$x"; cp -R "$RP/$x" "$COPY/$x" || return 1
  done
  sed -i -E 's/^min_interval *=.*/min_interval = 10.0/; s/^jitter *=.*/jitter = 8.0/; s/^retries *=.*/retries = 4/; s/^auto_update *=.*/auto_update = false/' "$set" || return 1
  grep -q '^min_interval = 10.0' "$set" && grep -q '^rpr = true' "$set" && grep -q '^race_id = true' "$set"
}

redo() {   # YYYY/MM/DD, file name, region, % rated now, runners now
  local old new pct races n rc better="" kept=""
  old=$(live "$3" "$2"); new="$COPY/data/region/$3/all/$2.csv"
  scrape "$COPY" "$1" "$3" --clean; rc=$?
  read -r pct races n < <(rated "$new")
  used=$((used + races))
  if [ $rc -ne 0 ]; then
    rm -f "$new"
    if [ "$5" -gt 0 ]; then kept=", old file kept"; fi
    if [ $rc -eq 2 ]; then log "$1 $3: BLOCKED by Racing Post - stopping$kept"
    else log "$1 $3: new scrape FAILED$kept"; fi
    return $rc
  fi
  if [ "$n" -eq 0 ] && [ "$5" -eq 0 ]; then            # a day with no racing there
    touch "$STATE/none.$3.$2"; rm -f "$new"; return 0
  fi
  if [ "$pct" -gt "$4" ] && [ $((n * 100)) -ge $(($5 * 98)) ]; then better=1; fi
  if [ "$pct" -ge "$4" ] && [ "$n" -gt "$5" ]; then better=1; fi      # a missing or half-finished day
  if [ -z "$better" ]; then
    log "$1 $3: ratings no better ($4%, now $pct% of $n runners, had $5), old file kept"; rm -f "$new"; return 0
  fi
  if [ -f "$old" ] && [ ! -f "$KEEP/$3/$2.csv" ]; then
    mkdir -p "$KEEP/$3" && cp "$old" "$KEEP/$3/$2.csv" || { log "$1 $3: couldn't keep a copy of the old file (disk full?), nothing changed"; return 1; }
  fi
  mkdir -p "$(dirname "$old")" && mv -f "$new" "$old" && rm -f "$STATE/half.$3.$2"
  log "$1 $3: ratings $4% -> $pct% ($races races)"
}

go_back() {   # how many days ago, in the order to do them
  local back d f r rc pct races n when times used=0 due=0
  if [[ "$(said blocked)" > "$(day 2 %F)" ]]; then log "ratings: leaving Racing Post alone after a block, will try again in a day or two"; return 0; fi
  copy_scraper || { log "ratings: couldn't set up the second copy of the scraper, nothing done"; return 1; }
  for back in "$@"; do
    d=$(day "$back" %Y/%m/%d); f=$(day "$back" %Y_%m_%d)
    for r in gb ire; do
      wants $r "$f" || continue
      if [[ "$when" > "$(day 2 %F)" ]]; then continue; fi                      # give them a day or two
      if [ $used -ge $MAX_RACES ]; then log "ratings: stopping after $used races, the rest next time"; return 0; fi
      echo "$TODAY $(( ${times:-0} + 1 ))" > "$STATE/tried.$r.$f"
      due=1
      redo "$d" "$f" $r "$pct" "$n"; rc=$?
      if [ $rc -eq 2 ]; then return 2; fi
      if [ $rc -eq 0 ] && [ "$back" -gt $LAST ]; then echo "$TODAY $MAX_TRIES" > "$STATE/tried.$r.$f"; fi   # an older day: once is enough
    done
  done
  if [ $due -eq 0 ]; then log "ratings: nothing due"; fi
}

# ── Asking for older days, looking, and installing ──────────────────────────
ask() {   # YYYY-MM-DD ...
  local d r pct races n when times want=0 left=0 first=0
  if [ $# -eq 0 ]; then echo "Say which days, like: ~/rp_nightly.sh --days 2026-10-22 2026-10-23"; exit 1; fi
  for d in "$@"; do
    if [[ ! "$d" =~ ^20[0-9][0-9]-[0-9][0-9]-[0-9][0-9]$ ]] || ! date -d "$d" +%F >/dev/null 2>&1; then echo "This isn't a date: $d. Nothing has been saved."; exit 1; fi
  done
  for d in "$@"; do
    if [ "$(days_ago "$d")" -lt $FIRST ]; then echo "$d is too recent, the nightly run will do it anyway."; continue; fi
    rm -f "$STATE"/{none,tried}.{gb,ire}."${d//-/_}"
    echo "$d" >> "$DAYS"
  done
  [ -f "$DAYS" ] || exit 0
  sort -ru -o "$DAYS" "$DAYS"
  for r in gb ire; do
    for d in $(older); do if wants $r "$(day "$d" %Y_%m_%d)"; then left=$((left + (races ? races : 20))); fi; done
    for d in $(seq $FIRST $LAST); do if wants $r "$(day "$d" %Y_%m_%d)"; then first=$((first + (races ? races : 20))); fi; done
  done
  want=$(older | wc -l)
  echo "Older days to do: $want, about $left races."
  if [ "$want" -gt 0 ]; then echo "The 06:15 run will work through them after the most recent days, a bit each night. Allow about $(( (left + first + 39) / 40 )) nights. There's nothing else for you to do."; fi
}

check() {
  local back f r pct races n note cell file low=0 all=0 left=0
  echo "Finishers with a Racing Post Rating, by day (and how many races)"
  echo
  printf '  %-12s%-14s%-14s\n' "" GB Ireland
  for back in $(seq 1 $LAST); do
    f=$(day "$back" %Y_%m_%d); note="done"; cell=()
    for r in gb ire; do
      read -r pct races n < <(rated "$(live $r "$f")")
      if [ ! -f "$(live $r "$f")" ]; then cell+=("no file"); if [ $r = gb ]; then note="to do"; fi; continue; fi
      if [ "$n" -eq 0 ]; then cell+=("-"); continue; fi
      cell+=("$pct% ($races)")
      if [ "$pct" -lt $RATED ]; then note="to do"; fi
    done
    if [ "${cell[0]}${cell[1]}" = "--" ]; then note="no racing"
    elif [ "$note" = "to do" ] && [ "$back" -lt $FIRST ]; then note="too soon"; fi
    printf '  %-12s%-14s%-14s%s\n' "$(day "$back" '%a %d %b')" "${cell[0]}" "${cell[1]}" "$note"
  done
  for file in "$RP"/data/region/{gb,ire}/all/20??_??_??.csv; do
    if [ ! -f "$file" ] || [[ ! "$(basename "$file" .csv)" < "$(day $LAST %Y_%m_%d)" ]]; then continue; fi
    read -r pct races n < <(rated "$file")
    if [ "$n" -eq 0 ]; then continue; fi
    all=$((all + 1))
    if [ "$pct" -lt $RATED ]; then low=$((low + 1)); left=$((left + races)); fi
  done
  echo; echo "  Older files: $low of $all are under $RATED%, $left races in all."
  if [ -s "$DAYS" ]; then echo; echo "  Older days asked for: $(older | wc -l) of $(wc -l < "$DAYS") still to do."; fi
  if [ -n "$(said blocked)" ]; then echo; echo "  Racing Post last blocked us on $(said blocked)."; fi
  if [ ! -f "$(live gb "$(day 1 %Y_%m_%d)")" ]; then echo; echo "  Yesterday's results aren't here yet. The 06:15 run gets them."; fi
  if [ -n "$(said update)" ]; then echo; echo "  rpscrape-community has an update waiting. Only take it if scraping stops working."; fi
}

stopped() { echo; echo "STOPPED: $*"; echo "Nothing has been changed."; exit 1; }

install_me() {
  local me=$ROOT/rp_nightly.sh src old=$ROOT/rp_nightly.sh.before-ratings
  src=$(readlink -f "$0")
  echo "Formintel nightly scrape $VERSION"
  echo
  [ -x "$PY" ] || stopped "can't find the scraper's Python at $PY. Is this the droplet?"
  [ -f "$RP/scripts/rpscrape.py" ] || stopped "can't find the scraper at $RP."
  grep -q '^min_interval *=' "$RP/settings/user_settings.toml" 2>/dev/null || stopped "user_settings.toml isn't the one written for Formintel."
  if [ -f "$me" ] && ! grep -q '^VERSION="v2' "$me"; then
    # the version this replaces: it skips a day for good once it has any rows
    if ! grep -qF '[ "$(rows "$out")" -gt 0 ] && continue' "$me"; then
      echo "Your nightly script isn't the one written in October. This is what's there:"; echo; cat "$me"
      stopped "send Claude everything above."
    fi
    echo "Checked: the old script is the October one, and it never goes back to a day it already has."
    cp "$me" "$old" && echo "Kept the old script as $(basename "$old")."
  fi
  mkdir -p "$STATE"
  cp "$src" "$me.new" && chmod +x "$me.new" && mv -f "$me.new" "$me" || stopped "couldn't write $me."
  echo "Installed as $me."
  if crontab -l 2>/dev/null | grep -v '^ *#' | grep -q 'rp_nightly\.sh'; then
    echo "It's already scheduled: $(crontab -l | grep -v '^ *#' | grep 'rp_nightly\.sh' | head -1 | cut -d' ' -f1-5)"
  else
    echo "NOT SCHEDULED: there's no line for it in crontab. Tell Claude."
  fi
  echo
  check
}

# ── Which job? ──────────────────────────────────────────────────────────────
case "$1" in
  --check)   check; exit 0 ;;
  --install) install_me; exit 0 ;;
  ""|--ratings) ;;
  --days)    mkdir -p "$STATE"; shift; ask "$@"; exit 0 ;;
  *) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 1 ;;
esac

mkdir -p "$STATE"
# One at a time. The nightly run waits its turn; the others don't.
exec 9> "$ROOT/.rp_nightly.lock"
if [ -z "$1" ]; then flock -w 7200 9 || { log "another run is still going after 2 hours, skipping tonight"; exit 1; }
else flock -n 9 || { echo "The scraper is already running. Try again when it's finished."; exit 1; }; fi

todo=$(older)
case "$1" in
  "")        log "---- nightly run ----"; new_results && go_back $(seq $LAST -1 $FIRST) $todo ;;
  --ratings) log "---- ratings ----"; go_back $(seq $LAST -1 $FIRST) $todo ;;
esac
if [ -n "$todo" ]; then log "older days asked for: $(older | wc -l) still to do"; fi

find "$STATE" -type f -mtime +150 -delete        # old notes about days long gone
# keep the detail log from growing forever
if [ -f "$LOG.detail" ]; then tail -n 5000 "$LOG.detail" > "$LOG.detail.tmp" && mv "$LOG.detail.tmp" "$LOG.detail"; fi
