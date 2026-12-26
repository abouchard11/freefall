#!/bin/bash
set -euo pipefail
# In a clone of walidboulanouar/freefall on a Mac.
base=855d3eeb535fd69f07bb223c2dac695e5e71addf
head=fb81c6aaf7b8d993985c25a5d27c05dbed5e5f8c
git fetch --no-tags https://github.com/walidboulanouar/freefall.git "$base" refs/pull/3011/head
tmp=$(mktemp -d /tmp/ffp.XXXXXX)
mkdir "$tmp/main" "$tmp/pr" "$tmp/home"
git archive "$base" app | tar -xf - -C "$tmp/main"
git archive "$head" app | tar -xf - -C "$tmp/pr"
d=app/Tests/FreefallClientTests
# The first three tests need no API from this PR. Main gets them unchanged, with the fixture they use.
{ sed -n '1,72p' "$tmp/pr/$d/CaptureRecoveryTests.swift"; echo '}'; } > "$tmp/main/$d/CaptureRecoveryTests.swift"
cp "$tmp/pr/$d/QuietStreamTests.swift" "$tmp/main/$d/QuietStreamTests.swift"
for side in main pr; do
  rc=0
  HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$tmp/$side/app/scripts/test.sh" --no-parallel \
    --filter 'aHungSnapshotCannotKeepADeadStreamAlive|disappearingDisplayWithoutAStopCallback|oldCommandsAndElementsCannotCrossARecovery' > "$tmp/$side.log" 2>&1 || rc=$?
  echo "== $side, exit $rc"
  grep -E 'recorded an issue|Test run with' "$tmp/$side.log" | cut -c1-220
  if [ "$side" = main ]; then test "$rc" = 1 && grep -qF 'aHungSnapshotCannotKeepADeadStreamAlive() recorded an issue' "$tmp/main.log"; else test "$rc" = 0; fi
done
echo "Logs in $tmp"
