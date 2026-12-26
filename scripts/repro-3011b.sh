#!/bin/bash
set -euo pipefail
# In a clone of walidboulanouar/freefall on a Mac. Compares main, the version reviewed on December 26 and this PR.
base=13a28e303a24765b232ed25aacf3e4ef0905ec2b
reviewed=69e5490d76ade4b7852a45dbb63dc4fcb3552c0a
head=3ee99a6f4fc7e0cbadb36a98f0001397094fb166
git fetch --no-tags https://github.com/walidboulanouar/freefall.git "$base" refs/pull/3011/head
tmp=$(mktemp -d /tmp/ffp.XXXXXX)
mkdir "$tmp/home"
for v in main:$base reviewed:$reviewed pr:$head; do
  mkdir "$tmp/${v%:*}"; git archive "${v#*:}" app | tar -xf - -C "$tmp/${v%:*}"
done
d=app/Tests/FreefallClientTests
# main: the first three tests need no API from this PR. They are copied unchanged, with the fixture they use.
{ sed -n '1,72p' "$tmp/pr/$d/CaptureRecoveryTests.swift"; echo '}'; } > "$tmp/main/$d/CaptureRecoveryTests.swift"
cp "$tmp/pr/$d/QuietStreamTests.swift" "$tmp/main/$d/QuietStreamTests.swift"
# reviewed: today's tests, plus the two names they call that it doesn't have. No behavior changes.
cp -R "$tmp/pr/app/Tests/." "$tmp/reviewed/app/Tests/"
c="$tmp/reviewed/app/Sources/FreefallClient"
perl -0pi -e 's/(    var captureStartTimeout: DispatchWorkItem\?\n)/$1    var liveDisplays: () -> [DisplayGeometry] = { Displays.all() }\n/' "$c/ClientSession.swift"
perl -0pi -e 's/(    static func stoppedByUser\()/    static func endedAlready(_ error: Error) -> Bool { false }\n$1/' "$c/Capture.swift"
recovery='aHungSnapshotCannotKeepADeadStreamAlive|disappearingDisplayWithoutAStopCallback|oldCommandsAndElementsCannotCrossARecovery'
review='heldInputCanBeReleasedWhileCaptureIsDown|theSessionsDisplayPickDoesNotStopTheCaptureFollowingItsApp|followingTheAppToAnotherDisplayKeepsTheQueue'
check() {  # <version> <tests> <expected exit>
  local rc=0 log="$tmp/$1-$3.log"
  HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$tmp/$1/app/scripts/test.sh" --no-parallel --filter "$2" > "$log" 2>&1 || rc=$?
  echo "== $1, exit $rc"
  grep -E 'Test [A-Za-z]+\(\) (passed|failed)|Test run with' "$log" | sed -E 's/^[^A-Za-z]*//; s/ after [0-9.]+ seconds//'
  test "$rc" = "$3"
}
check main "$recovery" 1
check reviewed "$review" 1
check pr "$recovery|$review" 0
echo "Logs in $tmp"
