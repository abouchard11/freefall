#!/bin/bash
# bash scripts/record.sh /path/to/freefall-clone <main sha> <#2890 sha> <#2891 sha>
# Needs macOS 26, Swift 6.3, FFmpeg and Screen Recording permission. Records only its own window. Sends no input.
set -euo pipefail
repo=${1:?clone}; main=${2:?main}; a=${3:?2890}; b=${4:?2891}
mkdir runs evidence clips
T=app/Tests
for spec in main:$main 2890:$a 2891:$b; do
  mkdir "runs/${spec%:*}"; git -C "$repo" archive "${spec#*:}" app | tar -xf - -C "runs/${spec%:*}"
done
# main gets the PRs' test files and nothing else
cp runs/2890/$T/FreefallCoreTests/SafetyTests.swift runs/main/$T/FreefallCoreTests/
cp runs/2891/$T/FreefallClientTests/MaskHistoryTests.swift runs/main/$T/FreefallClientTests/
for v in main 2890 2891; do
  (cd runs/$v/app && swift build --build-tests -j 6) > "evidence/build-$v.log" 2>&1
  bin=runs/$v/app/.build/debug
  swiftc -parse-as-library -swift-version 5 -I "$bin/Modules" scripts/Probe.swift "$bin"/FreefallCore.build/*.o "$bin"/FreefallClient.build/*.o -o runs/$v/probe
  for k in 2890 2891; do
    if [[ $v == main || $v == "$k" ]]; then
      mkdir -p evidence/$v-$k; echo "== $v / #$k"; (cd evidence/$v-$k && ../../runs/$v/probe "$k") | tee evidence/$v-$k/observed.txt
    fi
  done
done
swiftc -swift-version 5 scripts/Window.swift -o runs/Window
MAIN_SHA=${main:0:7} PR_SHA=${a:0:7} runs/Window 2890
MAIN_SHA=${main:0:7} PR_SHA=${b:0:7} runs/Window 2891
