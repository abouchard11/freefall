#!/bin/bash
set -euo pipefail
# In a clone of walidboulanouar/freefall on a Mac. main gets the test files from this PR and nothing else.
base=855d3eeb535fd69f07bb223c2dac695e5e71addf
head=10f4ab5e742a317bd8c1365f3fbc33f629bb5953
git fetch --no-tags https://github.com/walidboulanouar/freefall.git "$base" "refs/pull/2890/head"
tmp=$(mktemp -d /tmp/ffp.XXXXXX)
mkdir "$tmp/main" "$tmp/pr" "$tmp/home"
git archive "$base" app | tar -xf - -C "$tmp/main"
git archive "$head" app | tar -xf - -C "$tmp/pr"
cp "$tmp/pr/app/Tests/FreefallCoreTests/SafetyTests.swift" "$tmp/main/app/Tests/FreefallCoreTests/SafetyTests.swift"
cp "$tmp/pr/app/Tests/FreefallClientTests/FrameGateDriftTests.swift" "$tmp/main/app/Tests/FreefallClientTests/FrameGateDriftTests.swift"
cp "$tmp/pr/app/Tests/FreefallClientTests/FlightDispatchTests.swift" "$tmp/main/app/Tests/FreefallClientTests/FlightDispatchTests.swift"
for side in main pr; do
  rc=0
  HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$tmp/$side/app/scripts/test.sh" --no-parallel \
    --filter 'farApartChangesDoNotMakeTheSpaceBetweenThemStale|aDragChecksBothEndsAgainstTheSameFrame|maskingTheCenterOverridesDistantChanges|aReversalBetweenReportedFramesMakesTheTargetStale' > "$tmp/$side.log" 2>&1 || rc=$?
  echo "== $side, exit $rc"
  grep -E 'recorded an issue|Test run with' "$tmp/$side.log" | cut -c1-220
  if [ "$side" = main ]; then test "$rc" = 1 && grep -qF 'farApartChangesDoNotMakeTheSpaceBetweenThemStale() recorded an issue' "$tmp/main.log"; else test "$rc" = 0; fi
done
echo "Logs in $tmp"
