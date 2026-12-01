#!/bin/bash
# How many times Big Desktop Calendar has been downloaded, from GitHub's own counts.
#   installs: the disk image people get from the website's Download button (or the README)
#   updates:  the copy the app's updater downloads (releases from 1.1.0 on)
set -euo pipefail
gh api --paginate repos/zpphxd/big-desktop-calendar/releases --jq '.[] | .tag_name as $t | .assets[] | [$t, .name, .download_count] | @tsv' |
awk -F'\t' '
  $2 == "Big-Desktop-Calendar.dmg"        { inst[$1] += $3; installs += $3; tags[$1] = 1 }
  $2 == "Big-Desktop-Calendar-update.dmg" { upd[$1] += $3; updates += $3; tags[$1] = 1 }
  END {
    for (t in tags) printf "  %-10s %6d installs  %6d updates\n", t, inst[t], upd[t]
    printf "Total: %d installs, %d updates\n", installs, updates
  }'
