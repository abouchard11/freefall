#!/bin/bash
# bash scripts/record-2890.sh /path/to/freefall-clone <main sha> <#2890 sha>
# Needs macOS 26, Swift 6.3 and Screen Recording permission. Records only its own window. Sends no input.
set -euo pipefail
repo=${1:?clone}; main=${2:?main}; a=${3:?2890}
mkdir runs evidence clips
T=app/Tests
for spec in main:$main 2890:$a; do
  mkdir "runs/${spec%:*}"; git -C "$repo" archive "${spec#*:}" app | tar -xf - -C "runs/${spec%:*}"
done
# main gets the PR's test file and nothing else
cp runs/2890/$T/FreefallCoreTests/SafetyTests.swift runs/main/$T/FreefallCoreTests/
export CFFIXED_USER_HOME=$(mktemp -d /tmp/ffp.XXXXXX)  # settings and Keychain names of a throwaway home
for v in main 2890; do
  (cd runs/$v/app && swift build --build-tests -j 6) > "evidence/build-$v.log" 2>&1
  bin=runs/$v/app/.build/debug
  swiftc -parse-as-library -swift-version 5 -I "$bin/Modules" scripts/Probe.swift "$bin"/FreefallCore.build/*.o "$bin"/FreefallClient.build/*.o -o runs/$v/probe
  mkdir -p evidence/$v-2890; echo "== $v"; (cd evidence/$v-2890 && ../../runs/$v/probe 2890) | tee evidence/$v-2890/observed.txt
done
swiftc -swift-version 5 scripts/Window.swift -o runs/Window
MAIN_SHA=${main:0:7} PR_SHA=${a:0:7} runs/Window 2890
