#!/bin/bash
# Brings Formintel's scripts on the DROPLET up to date. Paste this on the PC, in PowerShell:
#
#   ssh root@odds.formintel.co.uk "curl -fsSL https://raw.githubusercontent.com/paulhessle-cyber/Racer/main/server/update.sh | bash"
#
# (Already logged in to the droplet? Then only the part between the quotes.)
#
#   1. the nightly results scrape (rp_nightly.sh), then any results it's missing
#   2. the odds proxy: a going for each track where a course reports them
#      separately (install-going.js)
#
# Safe to run again: whatever is already up to date is left as it is.

main() {
  local web=${FI_WEB:-https://raw.githubusercontent.com/paulhessle-cyber/Racer/main/server}
  local root=${FI_HOME:-/root} proxy node f bad=0        # FI_WEB and FI_HOME are only for testing

  echo "1. NIGHTLY RESULTS"
  if ! curl -fsSL "$web/rp_nightly.sh" -o /tmp/rp_nightly.sh; then echo "Couldn't download it."; bad=1
  else
    bash /tmp/rp_nightly.sh --install < /dev/null | sed '/^Results collected/,$d'
    if [ "${PIPESTATUS[0]}" != 0 ]; then bad=1
    else
      echo "Collecting any results that are missing. A full day's racing takes about five minutes:"
      echo
      bash "$root/rp_nightly.sh" < /dev/null
      echo; bash "$root/rp_nightly.sh" --check < /dev/null
    fi
  fi

  echo; echo "2. ODDS PROXY"
  proxy=$root/formintel-proxy
  node=$(command -v node)
  # node put in by nvm isn't on the path when a command is sent over ssh
  if [ -z "$node" ]; then for f in "$root"/.nvm/versions/node/*/bin/node /usr/local/bin/node /usr/bin/node; do if [ -x "$f" ]; then node=$f; fi; done; fi
  if [ ! -f "$proxy/server.js" ]; then echo "Can't find the proxy at $proxy. Nothing was changed."; bad=1
  elif [ -z "$node" ]; then echo "Can't find node. Nothing was changed."; bad=1
  elif ! curl -fsSL "$web/install-going.js" -o "$proxy/install-going.js"; then echo "Couldn't download the change. Nothing was changed."; bad=1
  else "$node" "$proxy/install-going.js" < /dev/null 2>&1 || bad=1; fi

  echo
  if [ $bad = 0 ]; then echo "ALL DONE."; else echo "SOMETHING DIDN'T WORK. Send Claude everything above."; fi
  return $bad
}
main "$@"
