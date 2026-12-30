#!/bin/bash
# Formintel nightly scrape v3.3 (30 Dec 2026). Runs on the DROPLET, from cron.
#
# At 06:15 it scrapes yesterday's GB and Irish results, then any of the last 7
# days that are missing, so a failed night fills itself in the next day.
#
# The scraper passes itself off as one of four browsers, picked at random, and
# Racing Post turns one of them away: most likely Edge, because the only copy of
# it to be had is from 2022. So one run in four failed however long it retried,
# and the next went straight through. v3.0 to v3.2 took that for a block and
# stopped for the day. Now it always uses the same up-to-date browser. If that
# one is turned away at the first page it tries the other two, once each, and
# sticks with whichever is let in. If none is, that's a real block, and it stops.
#
# Going back for ratings is SWITCHED OFF (RATINGS=off below). Tested on 29 December
# 2026: the three models pick winners just as well without Racing Post's ratings,
# so it isn't worth being blocked for them. If it's ever switched on again:
#
# Through the rest of the day it goes back for the ratings. RPR and Topspeed come
# out one to four days after a race, so the morning after there are hardly any.
# Every two hours it redoes one day's racing from one country:
#   - first, any day from 4 to 10 days old with under 80% of its finishers rated
#   - then any older days it has been asked for (--days), newest first
#
# It goes a little at a time because Racing Post blocks this droplet if it asks
# for much at once: on 1 October 2026 during a long catch-up, and on 29 December
# part-way through about 90 races in a row at half speed. If it's blocked it stops
# at once, rests for two days, then waits twice as long between goes. (The one on
# 29 December was at a first page, so it was probably only the browser.)
#
# A day is redone in a second copy of the scraper (~/rp_ratings), and the real
# file is only replaced if the new one came back whole and better rated. The first
# version is kept in ~/rp_first_scrape.
#
#   ~/rp_nightly.sh                  the 06:15 run: new results. Run it by hand to collect what's missing now
#   ~/rp_nightly.sh --older          one go at the ratings, if it's time (cron asks every hour)
#   ~/rp_nightly.sh --ratings        one go at the ratings now
#   ~/rp_nightly.sh --check          show what's been collected for each recent day (no scraping)
#   ~/rp_nightly.sh --days 2026-10-22 2026-09-06..2026-09-27 2026-08-22..2026-09-05:ire
#                                    older days to go back for: a day, a range, or one country only
#   bash rp_nightly.sh --install     put this version in place of the old one
#
# Results: ~/rpscrape-community/data/region/{gb,ire}/all/YYYY_MM_DD.csv
# Log:     ~/rp_nightly.log
# The PC collects the results with:  python weekly_update.py --pull --max-age-years 5

VERSION="v3.3"
ROOT=${FI_HOME:-/root}                 # FI_HOME, FI_TODAY and FI_NOW are only for testing
TODAY=${FI_TODAY:-$(date +%F)}
NOW=${FI_NOW:-$(date +%s)}
RP=$ROOT/rpscrape-community
PY=$RP/.venv/bin/python
LOG=$ROOT/rp_nightly.log
COPY=$ROOT/rp_ratings
KEEP=$ROOT/rp_first_scrape
STATE=$COPY/state
DAYS=$STATE/days                       # the older days asked for, one to a line: 2026-09-06 or 2026-08-22:ire

BROWSERS="chrome safari firefox"       # what the scraper passes itself off as, in order of preference
RATINGS=off       # going back for ratings: on or off. Run --install after changing it
RATED=80          # a day is done once this % of its finishers have an RPR
FIRST=4           # days old before going back: nearly all ratings are out by then
LAST=10           # days old when it stops trying, unless the day is asked for
GAP=2             # hours between goes at the ratings, to begin with
MAX_TRIES=4       # times to redo any one day
MIN_FREE=150      # MB of memory it needs free to go back for ratings, so the other bots on here aren't squeezed
export PYTHONUNBUFFERED=1

watched() { [ -t 1 ] || [ -n "$SSH_CONNECTION" ]; }        # run by hand, not by cron
log()  { echo "$(date '+%F %T') $*" >> "$LOG"; if watched; then echo "$*"; fi; }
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

# Runs the scraper as one particular browser rather than a random one. Turned
# away at the very first page, it gives up in half a minute instead of fifteen.
runner() {
  cat > "$STATE/rp_run.py" <<'PY'
import os
import runpy
import sys

sys.path.insert(0, os.getcwd())                 # the scraper's own scripts folder
import utils.network as net

net.BROWSERS = (os.environ["FI_BROWSER"],)
get, begun = net.NetworkClient.get, []


def first_page_quickly(self, url, *a, **k):
    if not begun and not a and "retries" not in k:
        k["retries"] = 3                        # that's two goes
    try:
        page = get(self, url, *a, **k)
    except net.PersistentBlockError:
        if not begun:
            print("FIRST PAGE REFUSED", flush=True)
        raise
    begun.append(1)
    return page


net.NetworkClient.get = first_page_quickly
sys.argv[0] = "rpscrape.py"
runpy.run_path("rpscrape.py", run_name="__main__")
PY
}

# One day from Racing Post: 0 = worked, 2 = we are being blocked, 1 = anything else.
# The "n" answers rpscrape's "Update available?", which would crash a run with no keyboard.
scrape() {   # scraper folder, YYYY/MM/DD, region, [--clean]
  local out="$STATE/last_output" rc b away=""
  for b in $(printf '%s\n' "$(said browser)" $BROWSERS | awk 'NF && !seen[$0]++'); do
    ( cd "$1/scripts" && FI_BROWSER=$b timeout 5400 "$PY" "$STATE/rp_run.py" -d "$2" -r "$3" ${4:+"$4"} ) <<< n > "$out" 2>&1
    rc=$?
    cat "$out" >> "$LOG.detail"
    if grep -q "Update available" "$out"; then echo "$TODAY" > "$STATE/update"; fi
    if grep -q "^FIRST PAGE REFUSED" "$out"; then away="$away $b"; continue; fi
    if [ -n "$away" ]; then log "Racing Post turned us away as$away but let us in as $b, so it's $b from now on"; fi
    echo "$b" > "$STATE/browser"
    if grep -q "^Failed to" "$out"; then return 1; fi        # the day's list of races didn't load
    if [ $rc -eq 0 ]; then return 0; fi
    if grep -q "blocked (status" "$out"; then break; fi      # let in, then shut out part-way: that's a block
    return 1
  done
  if ! resting; then slower=1; fi                            # a new block, not the last one still going on
  echo "$TODAY" > "$STATE/blocked"; return 2
}

# ── Step 1: new results ─────────────────────────────────────────────────────
new_results() {
  local back d f r out half extra rc n done=0
  for back in 1 2 3 4 5 6 7; do                                                # yesterday first: that's the one that matters
    d=$(day $back %Y/%m/%d); f=$(day $back %Y_%m_%d)
    for r in gb ire; do
      if [ "$(said "none.$r.$f")" = yes ]; then continue; fi
      out=$(live $r "$f"); half="$STATE/half.$r.$f"
      if [ "$(rows "$out")" -gt 0 ] && [ ! -f "$half" ]; then continue; fi     # already have this day
      extra=""
      if [ -f "$out" ] && [ ! -f "$half" ]; then rm -f "$out"; extra="--clean"; fi   # empty file: start that day fresh
      touch "$half"                                                            # so a run that's cut off carries on from there
      scrape "$RP" "$d" $r $extra; rc=$?
      n=$(rows "$out"); done=$((done + 1))
      if [ $rc -eq 0 ]; then
        rm -f "$half"
        if [ "$n" -gt 0 ]; then log "$d $r: $n rows"; else log "$d $r: 0 rows (no racing there)"; fi
        if [ "$n" -eq 0 ] && [ $back -ge 2 ]; then echo yes > "$STATE/none.$r.$f"; fi    # still nothing a day later: don't ask again
        continue
      fi
      if [ "$n" -eq 0 ]; then rm -f "$half"; fi
      if [ $rc -eq 2 ]; then log "$d $r: BLOCKED by Racing Post, $n rows saved - stopping until tomorrow"; slow_down; return 2; fi
      log "$d $r: FAILED, $n rows saved - will retry tomorrow"
    done
  done
  if [ $done = 0 ]; then log "nothing to collect: the last 7 days are all here"; fi
}

# ── The rest of the day: go back for the ratings ────────────────────────────
gap() { local g; g=$(said gap); echo "${g:-$GAP}"; }
resting() { [[ "$(said blocked)" > "$(day 2 %F)" ]]; }
slow_down() {
  if [ "$RATINGS" != on ]; then return; fi
  local g; g=$(gap)
  if [ -n "$slower" ]; then g=$((g * 2)); if [ $g -gt 24 ]; then g=24; fi; echo $g > "$STATE/gap"; fi
  log "ratings: resting for two days, then one go every $g hours"
}

# Does this day still want doing? Also sets pct, races, n, when and times.
wants() {   # region, file name
  if [ "$(said "none.$1.$2")" = yes ]; then return 1; fi                       # no racing there that day
  read -r pct races n < <(rated "$(live "$1" "$2")")
  if [ "$n" -gt 0 ] && [ "$pct" -ge $RATED ]; then return 1; fi
  read -r when times <<< "$(said "tried.$1.$2")"
  [ "${times:-0}" -lt $MAX_TRIES ]
}

# Which countries an entry on the list is for
regions() { case "$1" in *:*) echo "${1#*:}" ;; *) echo "gb ire" ;; esac; }

# The older days still to do, newest first, as how many days ago they were: 114 or 129:ire
older() {
  local x d r pct races n when times
  for x in $(sort -ru "$DAYS" 2>/dev/null); do
    d=${x%:*}
    for r in $(regions "$x"); do
      if wants $r "${d//-/_}"; then echo "$(days_ago "$d")${x#"$d"}"; break; fi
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
    if [ $rc -eq 2 ]; then log "$1 $3: BLOCKED by Racing Post after $races races - stopping$kept"
    else log "$1 $3: new scrape FAILED$kept"; fi
    return $rc
  fi
  if [ "$n" -eq 0 ] && [ "$5" -eq 0 ]; then            # a day with no racing there
    echo yes > "$STATE/none.$3.$2"; rm -f "$new"; return 0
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

# One go: the next day that wants its ratings, from one country. A day that turns
# out to have no racing only costs a page, so it will look past a few of those.
one_go() {
  local x back d f r rc pct races n when times used=0 looked=0
  for x in $(seq $LAST -1 $FIRST) $(older); do
    back=${x%:*}; d=$(day "$back" %Y/%m/%d); f=$(day "$back" %Y_%m_%d)
    for r in $(regions "$x"); do
      wants $r "$f" || continue
      if [ "${times:-0}" -gt 0 ] && [[ "$when" > "$(day 2 %F)" ]]; then continue; fi       # give them a day or two
      if [ $used -gt 0 ] || [ $looked -ge 5 ]; then return 0; fi
      if [ $looked -eq 0 ]; then
        copy_scraper || { log "ratings: couldn't set up the second copy of the scraper, nothing done"; return 1; }
        echo "$NOW" > "$STATE/last"
      fi
      looked=$((looked + 1))
      echo "$TODAY $(( ${times:-0} + 1 ))" > "$STATE/tried.$r.$f"
      redo "$d" "$f" $r "$pct" "$n"; rc=$?
      if [ $rc -eq 2 ]; then slow_down; return 2; fi
      if [ $rc -eq 0 ] && [ "$back" -gt $LAST ]; then echo "$TODAY $MAX_TRIES" > "$STATE/tried.$r.$f"; fi   # an older day: once is enough
    done
  done
  if [ $looked -eq 0 ]; then return 3; fi                                      # nothing needs doing
}

# ── Asking for older days, looking, and installing ──────────────────────────
ask() {   # 2026-10-22, 2026-09-06..2026-09-27 or either of those with :gb or :ire
  local x d f last only list=() r pct races n when times left=0 goes=0 spare
  if [ $# -eq 0 ]; then echo "Say which days, like: ~/rp_nightly.sh --days 2026-10-22 2026-09-06..2026-09-27"; exit 1; fi
  for x in "$@"; do
    if [[ ! "$x" =~ ^(20[0-9]{2}-[0-9]{2}-[0-9]{2})(\.\.(20[0-9]{2}-[0-9]{2}-[0-9]{2}))?(:gb|:ire)?$ ]]; then echo "I can't read this one: $x. Nothing has been saved."; exit 1; fi
    d=${BASH_REMATCH[1]}; last=${BASH_REMATCH[3]:-$d}; only=${BASH_REMATCH[4]}
    if ! date -d "$d" +%F >/dev/null 2>&1 || ! date -d "$last" +%F >/dev/null 2>&1 || [[ "$d" > "$last" ]]; then echo "Those dates don't work: $x. Nothing has been saved."; exit 1; fi
    while [[ ! "$d" > "$last" ]]; do list+=("$d$only"); d=$(date -d "$d + 1 day" +%F); done
  done
  for x in "${list[@]}"; do
    d=${x%:*}
    if [ "$(days_ago "$d")" -lt $FIRST ]; then echo "$d is too recent, the nightly run will do it anyway."; continue; fi
    for r in $(regions "$x"); do                       # asked for, so start counting afresh
      echo no > "$STATE/none.$r.${d//-/_}"; echo "never 0" > "$STATE/tried.$r.${d//-/_}"
    done
    echo "$x" >> "$DAYS"
  done
  [ -f "$DAYS" ] || exit 0
  sort -ru -o "$DAYS" "$DAYS"
  for x in $(older); do
    f=$(day "${x%:*}" %Y_%m_%d)
    for r in $(regions "$x"); do
      if ! wants $r "$f"; then continue; fi
      if [ "$races" -gt 0 ]; then left=$((left + races)); goes=$((goes + 1))
      elif [ ! -f "$(live $r "$f")" ]; then left=$((left + 20)); goes=$((goes + 1)); fi
    done
  done
  spare=$(( 24 / $(gap) - 2 ))                         # two goes a day are for the days just gone
  if [ $spare -lt 1 ]; then spare=1; fi
  echo "Older days to do: $(older | wc -l), about $left races."
  if [ $left -gt 0 ]; then echo "One day from one country every $(gap) hours, newest first. Days to allow: about $(( (goes + spare - 1) / spare )). There's nothing else for you to do."; fi
}

check() {
  local back f r pct races n note cell file low=0 all=0 left=0 gone=""
  if [ "$RATINGS" != on ]; then
    echo "Results collected, by day (races)"; echo
    printf '  %-12s%-10s%-10s\n' "" GB Ireland
    for back in $(seq 1 $LAST); do
      f=$(day "$back" %Y_%m_%d); cell=()
      for r in gb ire; do
        read -r pct races n < <(rated "$(live $r "$f")")
        if [ "$races" -gt 0 ]; then cell+=("$races"); elif [ -f "$(live $r "$f")" ] || [ "$(said "none.$r.$f")" = yes ]; then cell+=("-"); else cell+=("no file"); if [ "$back" -le 7 ]; then gone=1; fi; fi
      done
      printf '  %-12s%-10s%-10s\n' "$(day "$back" '%a %d %b')" "${cell[0]}" "${cell[1]}"
    done
    if [ -n "$gone" ]; then echo; echo "  The 06:15 run collects anything that says 'no file'. To do it now: ~/rp_nightly.sh"; fi
    if [ -n "$(said blocked)" ]; then echo; echo "  Racing Post last blocked us on $(said blocked)."; fi
    if [ -n "$(said update)" ]; then echo; echo "  rpscrape-community has an update waiting. Only take it if scraping stops working."; fi
    return
  fi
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
  if [ -n "$(said blocked)" ]; then echo; echo "  Racing Post last blocked us on $(said blocked). It rests for two days after that."; fi
  echo; echo "  Going back for ratings once every $(gap) hours."
  if [ ! -f "$(live gb "$(day 1 %Y_%m_%d)")" ]; then echo; echo "  Yesterday's results aren't here yet. The 06:15 run gets them."; fi
  if [ -n "$(said update)" ]; then echo; echo "  rpscrape-community has an update waiting. Only take it if scraping stops working."; fi
}

stopped() { echo; echo "STOPPED: $*"; echo "Nothing has been changed."; exit 1; }

install_me() {
  local me=$ROOT/rp_nightly.sh src old=$ROOT/rp_nightly.sh.before-ratings cron every="15 0-5,7-23 * * * $ROOT/rp_nightly.sh --older"
  src=$(readlink -f "$0")
  echo "Formintel nightly scrape $VERSION"
  echo
  [ -x "$PY" ] || stopped "can't find the scraper's Python at $PY. Is this the droplet?"
  [ -f "$RP/scripts/rpscrape.py" ] || stopped "can't find the scraper at $RP."
  grep -q '^min_interval *=' "$RP/settings/user_settings.toml" 2>/dev/null || stopped "user_settings.toml isn't the one written for Formintel."
  if [ -f "$me" ] && ! grep -q '^VERSION="v[2-9]' "$me"; then
    # the version this replaces: it skips a day for good once it has any rows
    if ! grep -qF '[ "$(rows "$out")" -gt 0 ] && continue' "$me"; then
      echo "Your nightly script isn't the one written in October. This is what's there:"; echo; cat "$me"
      stopped "send Claude everything above."
    fi
    echo "Checked: the old script is the October one, and it never goes back to a day it already has."
    cp "$me" "$old" && echo "Kept the old script as $(basename "$old")."
  fi
  mkdir -p "$STATE"
  if [ -f "$me" ] && grep -q '^VERSION="v3.[012]"' "$me"; then rm -f "$STATE/blocked"; fi      # those called a turned-away browser a block
  cp "$src" "$me.new" && chmod +x "$me.new" && mv -f "$me.new" "$me" || stopped "couldn't write $me."
  echo "Installed as $me."
  cron=$(crontab -l 2>/dev/null)
  if ! grep -v '^ *#' <<< "$cron" | grep -v -e --older | grep -q 'rp_nightly\.sh'; then
    echo "NOT SCHEDULED: there's no line for it in crontab. Tell Claude."
  else
    echo "It's already scheduled for the night: $(grep -v '^ *#' <<< "$cron" | grep -v -e --older | grep 'rp_nightly\.sh' | head -1 | cut -d' ' -f1-5)"
    if [ "$RATINGS" != on ]; then
      if grep -q 'rp_nightly\.sh --older' <<< "$cron"; then
        if [ ! -f "$ROOT/crontab.before-older" ]; then printf '%s\n' "$cron" > "$ROOT/crontab.before-older"; fi     # just in case
        grep -v 'rp_nightly\.sh --older' <<< "$cron" | crontab -
      fi
      if crontab -l 2>/dev/null | grep -q 'rp_nightly\.sh --older'; then echo "Couldn't take the ratings out of crontab. Tell Claude."
      else echo "Going back for old ratings is switched off. It only collects each day's new results."; fi
      echo; check; return
    fi
    if ! grep -qxF "$every" <<< "$cron"; then
      if [ ! -f "$ROOT/crontab.before-older" ]; then printf '%s\n' "$cron" > "$ROOT/crontab.before-older"; fi       # just in case
      { grep -v 'rp_nightly\.sh --older' <<< "$cron"; echo "$every"; } | crontab -
    fi
    if crontab -l 2>/dev/null | grep -qxF "$every"; then echo "And for the ratings: a little every $(gap) hours for the rest of the day."
    else echo "Couldn't add the ratings to crontab. Tell Claude."; fi
  fi
  echo
  check
}

# ── Which job? ──────────────────────────────────────────────────────────────
case "$1" in
  --older|--ratings|--days)
    if [ "$RATINGS" != on ]; then
      if [ "$1" != --older ]; then echo "Going back for ratings is switched off (RATINGS=off in this script)."; fi
      exit 0
    fi ;;
esac
case "$1" in
  --check)   check; exit 0 ;;
  --install) install_me; exit 0 ;;
  ""|--ratings|--older) ;;
  --days)    mkdir -p "$STATE"; shift; ask "$@"; exit 0 ;;
  *) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 1 ;;
esac

mkdir -p "$STATE"; runner
# One at a time. The nightly run waits its turn; the others don't.
exec 9> "$ROOT/.rp_nightly.lock"
if [ -z "$1" ]; then
  if ! flock -n 9; then
    if watched; then echo "It's already running. Waiting for that to finish."; fi
    flock -w 7200 9 || { log "another run is still going after 2 hours, skipping tonight"; exit 1; }
  fi
else flock -n 9 || { echo "The scraper is already running. Try again when it's finished."; exit 1; }; fi

case "$1" in
  "") if watched; then log "---- run by hand ----"; else log "---- nightly run ----"; fi; new_results ;;
  --older)
    last=$(said last)
    if resting || [ $((NOW - ${last:-0})) -lt $(( $(gap) * 3600 - 900 )) ]; then exit 0; fi       # not time yet
    free=$(awk '/^MemAvailable/ { print int($2 / 1024) }' /proc/meminfo)
    if [ "${free:-$MIN_FREE}" -lt $MIN_FREE ]; then log "ratings: only $free MB of memory free, leaving this one out"; exit 0; fi
    one_go ;;
  --ratings)
    if resting; then echo "Racing Post blocked us on $(said blocked), so I'm leaving it alone for two days."; exit 0; fi
    one_go
    if [ $? -eq 3 ]; then echo "Nothing needs its ratings at the moment."; fi ;;
esac

find "$STATE" -type f -mtime +150 -delete        # old notes about days long gone
# keep the detail log from growing forever
if [ -f "$LOG.detail" ]; then tail -n 5000 "$LOG.detail" > "$LOG.detail.tmp" && mv "$LOG.detail.tmp" "$LOG.detail"; fi
