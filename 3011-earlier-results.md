# #3011: earlier results

These results are for versions before December 26. The current description is on the [pull request](https://github.com/walidboulanouar/freefall/pull/3011).

### Earlier results on `c997dee`

`make ci` passed on `c997dee` on macOS 26.7.4 (Apple M4). All 10 schema checks and 391 Rust tests passed. Python had 8,036 passes and 45 skips. Swift had 781 passes and six skips. The repository’s security checks passed with the existing exclusions. The report-only mypy step listed 140 diagnostics. Rust warned about stripping debug symbols, and the tests ran successfully.

Same test from [CaptureRecoveryTests.swift](https://github.com/walidboulanouar/freefall/blob/c997dee58a5d63a229c79b6e3fc374ca0d1534d5/app/Tests/FreefallClientTests/CaptureRecoveryTests.swift#L10-L23), with only the test copied to main. An unanswered snapshot blocks recovery on main. The old stream then accepts a late frame.

<details>
<summary>Upstream main a85dec9 · exit 1 / PR c997dee · exit 0</summary>

**Main**
```text
◇ Test run started.
↳ Testing Library Version: 1902
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite CaptureRecoveryTests started.
◇ Test aHungSnapshotCannotKeepADeadStreamAlive() started.
✘ Test aHungSnapshotCannotKeepADeadStreamAlive() recorded an issue at CaptureRecoveryTests.swift:19:9: Expectation failed: (stops → 0) == 1
✘ Test aHungSnapshotCannotKeepADeadStreamAlive() recorded an issue at CaptureRecoveryTests.swift:22:9: Expectation failed: (box.frames → [FreefallClient.CapturedFrame(jpeg: 1105 bytes, seq: 1, ts: 0.186451167, width: 160, height: 120, display: FreefallCore.DisplayGeometry(id: 1, x: -240.0, y: 40.0, widthPt: 80.0, heightPt: 60.0, scale: 2.0), changedRect: Optional([0, 0, 160, 120]), cropped: false, windows: nil, captured: Optional(0.043151792))]).isEmpty → false
✘ Test aHungSnapshotCannotKeepADeadStreamAlive() failed after 0.279 seconds with 2 issues.
✘ Suite CaptureRecoveryTests failed after 0.279 seconds with 2 issues.
✘ Test run with 1 test in 1 suite failed after 0.279 seconds with 2 issues.
```

**PR**
```text
◇ Test run started.
↳ Testing Library Version: 1902
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite CaptureRecoveryTests started.
◇ Test aHungSnapshotCannotKeepADeadStreamAlive() started.
✔ Test aHungSnapshotCannotKeepADeadStreamAlive() passed after 0.113 seconds.
✔ Suite CaptureRecoveryTests passed after 0.113 seconds.
✔ Test run with 1 test in 1 suite passed after 0.113 seconds.
```
</details>

<details>
<summary>Interrupted wait · parent 11417f1 vs PR c997dee</summary>

**Before**
```text
◇ Test run started.
↳ Testing Library Version: 1902
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite CaptureWaitTests started.
◇ Test elapsedWaitNeedsTheNewPicture() started.
✘ Test elapsedWaitNeedsTheNewPicture() recorded an issue at CaptureWaitTests.swift:42:9: Expectation failed: (completed.isEmpty && s.busy && s.latest == nil → false) && (cancellations == 0 → <not evaluated>)
✘ Test elapsedWaitNeedsTheNewPicture() recorded an issue at CaptureWaitTests.swift:45:9: Expectation failed: (completed == ["timer"] && !s.busy → false) && (cancellations == 0 → <not evaluated>)
✘ Test elapsedWaitNeedsTheNewPicture() failed after 0.130 seconds with 2 issues.
✘ Suite CaptureWaitTests failed after 0.130 seconds with 2 issues.
✘ Test run with 1 test in 1 suite failed after 0.131 seconds with 2 issues.
```

**After**
```text
◇ Test run started.
↳ Testing Library Version: 1902
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite CaptureWaitTests started.
◇ Test elapsedWaitNeedsTheNewPicture() started.
✔ Test elapsedWaitNeedsTheNewPicture() passed after 0.119 seconds.
✔ Suite CaptureWaitTests passed after 0.119 seconds.
✔ Test run with 1 test in 1 suite passed after 0.120 seconds.
```
</details>

<details>
<summary>Additional comparison on main and the PR · missing display, hung snapshot and stale input</summary>

I ran the [three recovery tests](https://github.com/walidboulanouar/freefall/blob/c997dee58a5d63a229c79b6e3fc374ca0d1534d5/app/Tests/FreefallClientTests/CaptureRecoveryTests.swift#L10-L70) together. In this separate run I copied the three test bodies to main and used the PR’s synthetic display fixture. The fixture adds one line to supply a known display. Both builds used unmodified production code.

**Main `a85dec9`**
```text
Test aHungSnapshotCannotKeepADeadStreamAlive() failed after 0.264 seconds with 2 issues.
Test disappearingDisplayWithoutAStopCallback() failed after 0.027 seconds with 1 issue.
Test oldCommandsAndElementsCannotCrossARecovery() failed after 0.043 seconds with 4 issues.
Test run with 3 tests in 1 suite failed after 0.336 seconds with 7 issues.
```

**PR `c997dee`**
```text
Test aHungSnapshotCannotKeepADeadStreamAlive() passed after 0.092 seconds.
Test disappearingDisplayWithoutAStopCallback() passed after 0.004 seconds.
Test oldCommandsAndElementsCannotCrossARecovery() passed after 0.029 seconds.
Test run with 3 tests in 1 suite passed after 0.127 seconds.
```

The 50 focused Swift checks also passed on the PR, including the two possible orders of timer expiry and frame delivery, held input, Stop, timeouts, privacy holds and late callbacks.

</details>


<details>
<summary>Controlled interruption · when the wait finished and what happened to stale input</summary>

In a separate test, I opened a real ScreenCaptureKit stream restricted to the test panel. I removed the stream output and simulated the system stop callback during a 300 ms wait. Once capture resumed, I tried a click and a drag tied to the old frame, then a click tied to the replacement frame. Main accepted the old targets in dry run. The PR rejected them both. The new click was accepted on both builds. Neither run posted input.

The following observations came from each client. Frame numbers are local to each session. The wait result compares the number of frames sent when the wait finished with the count at interruption. A planned command is a dry-run decision.

**Main**

```text
old 3
ackFrame 3
wait before
new 4
click planned
drag planned
fresh planned
posted 0
```

**PR**

```text
old 2
ackFrame 3
wait after
new 3
click stale_target
drag stale_target
fresh planned
posted 0
```

</details>


## Physical trials

<details>
<summary>Earlier physical trial with the combined Mac build</summary>

This trial was separate from the video above.

On `11417f1`, screen capture came back on my MacBook (frame 53 on the LG, 54 on the laptop), but my task stopped after recording the first of two numbers. I reproduced one way this happens offline. Losing capture during a `wait` sent a permission NACK. The service treats that as Stop. I didn't record the wire event in the physical run.

In `c997dee` an in-flight wait can finish if it's the only command and no keys or mouse buttons are held. Both the timer and a fresh frame must arrive before the client acknowledges it. The client cancels the wait if the new picture is still missing 12 seconds after the timer expires. Stop, takeover, revoked permission and a failed restart still cancel it. Old coordinates, queued clicks, drags and element references don't carry over.

I repeated the physical unplug in Background mode on my signed 0.3.1 build with #2890 (`3cb8118`), #2891 (`b5f9183`) and this patch. I asked Freefall to record a number on the LG, wait and record a second number on the MacBook. Neither was in the prompt. The test generated the second number only after Core Graphics listed the built-in display alone.

| Observation | Frame | Same task |
| --- | ---: | --- |
| Last LG image | 30 | Active at disconnect, 8108 recorded |
| First MacBook image, +1.66 s | 31 | Active |
| Second note, +3.38 s | 32 | 2654 recorded |
| Completion observed, +4.62 s | 33 | Completed with both numbers |
| Follow-up, +10.13 s | 38 | Still completed |

These are poll times from the first observed display change. I relaunched the idle client to select the LG before starting. The task ID, app, helper and service stayed the same through the unplug. No resubmission or manual resume. This is one read-only task on a physical Mac. It doesn't establish that an interrupted input action can resume safely.

</details>

<details>
<summary>Earlier revision · offline tests, combined builds and idle disconnect</summary>

These results predate the final wait fix. The full CI result on the current head is above.

- Three offline tests failed against `1e96f8e` and pass here. They cover an unanswered snapshot and its late completion, a missing display without a stop callback, and old commands and element references after a restart. The 36 focused checks cover the original restart behavior, privacy holds, a hung filter update, a failed teardown and a user stop during recovery. In a combined run one test polled after the restart had already fired. It now checks the queued restart on the main queue without changing the delay.
- All six local CI targets passed. Swift ran in an isolated test home, with 770 passes and six opt-in skips in both parallel and serial runs. Python had 8,036 passes, 45 skips and 90.06% line coverage. All 10 schema checks and 391 Rust tests passed, including the release timing checks. Both Clippy targets and the repository’s security checks passed with the existing audit configuration.
- I combined #2890 at [`3cb8118`](https://github.com/walidboulanouar/freefall/commit/3cb8118daad272521da8f6bad01d03a14c6decbe), #2891 at [`b5f9183`](https://github.com/walidboulanouar/freefall/commit/b5f91834970b8a7be6465aeb9b1717fae3542dd7) and #3011 at [`e93d6ee`](https://github.com/walidboulanouar/freefall/commit/e93d6eec3b172302285fb9e27764e23d593c3e0a). All six merge orders produced identical files on `88548c8`. The `app` directory matches the build tested on `1e96f8e`. The combined Swift suite passed in parallel and serially with 819 passes and six opt-in skips each. Each pair passed the parallel and serial suites too. Both debug and release builds completed the five-step offline demo with the disclosure check intact.

In a separate local test I used a real ScreenCaptureKit stream restricted to the blank FixtureApp in Private mode and an in-memory connection. I simulated a missing display at frame 8 and got frame 9 from the same app. At frame 20 I removed the stream output and left the fallback screenshot unanswered. Capture resumed at 21 and continued to 32. I checked that each old stream’s JPEG cache was empty after recovery. A simulated user stop then stayed stopped for three seconds. The test posted zero input events and used no provider.

### Physical unplug on the earlier recovery patch

I unplugged an LG ultrawide while Freefall was capturing it in Background mode. This was one run on my local 0.3.1 build with [ce709e3](https://github.com/walidboulanouar/freefall/commit/ce709e3297074c27d66c3d37e0b2d9d629be6363), #2890 and #2891. It predates the switch to upstream’s restart scheduler. The two active runs above followed this idle test.

| Observation | Frame | JPEG size |
| --- | ---: | ---: |
| Last LG sample before removal | 12848 | 1280 × 540 |
| First MacBook sample, +0.701 s | 12849 | 1280 × 831 |
| Later MacBook sample, +11.057 s | 12872 | 1280 × 831 |

Times start when my poll of `CGGetActiveDisplayList` first showed only the built-in display. The first read at +0.189 s returned no image. I sampled the local control socket. Polling adds uncertainty to the timing. The app, service and login helper kept the same PIDs. I didn’t restart anything. Freefall was idle, so this checks capture recovery only. The stale-input checks above ran separately.

</details>


## Commands for the earlier revisions

<details>
<summary>Earlier revisions (`a85dec9`, `11417f1`, `c997dee`) · exact commits, test extraction and Swift commands</summary>

Run in Bash from the repository root. The extracts omit unrelated tests that need newer APIs. No production source changes. The test on each older revision should exit 1. The script checks that the expected assertion failed before continuing.

```bash
set -euo pipefail
work=$(mktemp -d)
tip=c997dee58a5d63a229c79b6e3fc374ca0d1534d5
parent=11417f156b9529acaf04f41ce2abd333ae9889b1
main=a85dec96ac00fbbd59b36a1f308a3b57c9a1c16a
git fetch --no-tags https://github.com/walidboulanouar/freefall.git "$main" refs/pull/3011/head
for ref in "$main" "$parent" "$tip"; do
  mkdir "$work/$ref"
  git archive "$ref" app | tar -xf - -C "$work/$ref"
done
testdir=app/Tests/FreefallClientTests
{ head -n 23 "$work/$tip/$testdir/CaptureRecoveryTests.swift"; echo '}'; } > "$work/$main/$testdir/CaptureRecoveryTests.swift"
{ head -n 59 "$work/$tip/$testdir/CaptureWaitTests.swift"; echo '}'; } > "$work/$parent/$testdir/CaptureWaitTests.swift"

# Run in a subshell with isolated preferences and build caches.
(
  export HOME=$(mktemp -d /tmp/ffv.XXXXXXXX)
  export CFFIXED_USER_HOME="$HOME" XDG_CONFIG_HOME="$HOME/.config"
  export SWIFTPM_MODULECACHE_OVERRIDE="$HOME/swiftmodules" CLANG_MODULE_CACHE_PATH="$HOME/clangmodules"
  check_test() {
    local rev="$1" testname="$2" rc=0 log="$work/$1-$2.log"
    (cd "$work/$rev" && app/scripts/test.sh --no-parallel --filter "$testname") > "$log" 2>&1 || rc=$?
    cat "$log"
    if [ "$rev" = "$tip" ]; then
      test "$rc" = 0 && grep -F "$testname() passed" "$log" || return 1
    else
      test "$rc" = 1 && grep -F "$testname() recorded an issue" "$log" || return 1
    fi
  }
  for ref in "$parent" "$tip"; do
    check_test "$ref" elapsedWaitNeedsTheNewPicture || exit 1
  done
  for ref in "$main" "$tip"; do
    check_test "$ref" aHungSnapshotCannotKeepADeadStreamAlive || exit 1
  done
  (cd "$work/$tip" && app/scripts/test.sh --no-parallel --filter CaptureWaitTests)
)
```
</details>

<details>
<summary>Reproduce the three-test comparison and 50 focused checks</summary>

Run in Bash from a Freefall checkout with both commits available. The first run should fail on all three named tests on main. Check the Swift Testing summary after the XCTest wrapper. The PR should pass all three.

```bash
set -euo pipefail
base=a85dec96ac00fbbd59b36a1f308a3b57c9a1c16a
head=c997dee58a5d63a229c79b6e3fc374ca0d1534d5
git fetch --no-tags https://github.com/walidboulanouar/freefall.git "$base" refs/pull/3011/head
tmp=$(mktemp -d /tmp/ff3011q.XXXXXX)
for rev in "$base" "$head"; do
  key=${rev:0:7}
  mkdir -p "$tmp/$key" "$tmp/home-$key"
  git archive "$rev" app | tar -xf - -C "$tmp/$key"
done
testfile=app/Tests/FreefallClientTests/CaptureRecoveryTests.swift
fixture=app/Tests/FreefallClientTests/QuietStreamTests.swift
{ sed -n '1,70p' "$tmp/c997dee/$testfile"; echo '}'; } > "$tmp/a85dec9/$testfile"
cp "$tmp/c997dee/$fixture" "$tmp/a85dec9/$fixture"
filter='aHungSnapshotCannotKeepADeadStreamAlive|disappearingDisplayWithoutAStopCallback|oldCommandsAndElementsCannotCrossARecovery'
for key in a85dec9 c997dee; do
  (
    cd "$tmp/$key"
    export HOME="$tmp/home-$key" CFFIXED_USER_HOME="$tmp/home-$key"
    export FREEFALL_KEYCHAIN_SERVICE="ai.freefall.tests.3011q.$key"
    expected=0
    if [[ $key == a85dec9 ]]; then expected=1; fi
    code=0
    app/scripts/test.sh -j 3 --no-parallel --filter "$filter" || code=$?
    test "$code" = "$expected"
    code=0
    app/scripts/test.sh --skip-build --no-parallel --filter "$filter" || code=$?
    test "$code" = "$expected"
  )
done
(
  cd "$tmp/c997dee"
  export HOME="$tmp/home-c997dee" CFFIXED_USER_HOME="$tmp/home-c997dee"
  export FREEFALL_KEYCHAIN_SERVICE=ai.freefall.tests.3011q.c997dee
  app/scripts/test.sh --skip-build --no-parallel --filter 'CaptureRecoveryTests|CaptureWaitTests|QuietStreamTests|CaptureRestartTests|CaptureStartTests|DisplayMoveTests'
)
```

</details>

<details>
<summary>Real display procedure and task prompt</summary>

For each Mac client, use a clean checkout of the listed revision on a Mac with a configured local service and the required app permissions.

```bash
FREEFALL_SIGNING=stable app/scripts/bundle.sh
open app/build/Freefall.app
```

Select the LG before starting, keep the laptop open and use Background mode. Show a random four-digit first number on the LG. After the first note, unplug only its video cable. Show a new random number on the laptop once it is the only active display. Check the original task ID and notes without restarting the task. This is the actual task prompt.

```text
Read-only monitor test. Use only note, wait and done. Do not send any input, speak, click, open apps, type or change anything. Read the large four-digit First number on the LG monitor. Immediately record it using a note with the digits. Then wait 10000 milliseconds and look at the next screenshot. While you still see the first number, issue only wait 10000 on each turn. The user will disconnect the display. Keep this task running and wait until you can actually see a different four-digit Second number on the MacBook. Record that number with another note and finish with done summarizing both numbers. The numbers are random test labels. Do not guess. If the second label is missing after 18 waits, finish with done saying timed out.
```

</details>

