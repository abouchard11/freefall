#!/bin/bash
# bash real-app/setup.sh <freefall clone> <provider, e.g. openai:gpt-6.1-terra>
# Builds main, the earlier and the current #2890 in /tmp/ffspeed and starts a test brain on port 8791 with a throwaway home.
# The provider's key comes from your environment, as for `freefall serve`. Needs Screen Recording permission for the terminal.
set -euo pipefail
repo=${1:?clone}; provider=${2:?provider}; here=$(cd "$(dirname "$0")" && pwd); R=/tmp/ffspeed; mkdir -p $R/out
git -C "$repo" fetch --no-tags https://github.com/walidboulanouar/freefall.git main refs/pull/2890/head
for v in main:855d3eeb535fd69f07bb223c2dac695e5e71addf fix:10f4ab5e742a317bd8c1365f3fbc33f629bb5953 new:07d9a236272fed9dd94fab116b716d72d1cf00b0; do
  d=$R/${v%:*}; mkdir $d; git -C "$repo" archive "${v#*:}" | tar -xf - -C $d
  (cd $d && patch -p1 < "$here/test-only-display.patch" && cd app && swift build -c release --product freefall-client)
done
cp "$here"/{trial.py,guard.py,run.py} $R; for f in Stage ButtonPad; do swiftc -O "$here/$f.swift" -o $R/$f; done; swiftc -swift-version 5 -O "$here/Rec.swift" -o $R/Rec
(cd $R/main && uv venv -q --python 3.12 .venv && uv pip install -q --python .venv/bin/python -e '.[dev]')
mktemp -d /tmp/ffs.XXXX > $R/home; T=$(cat $R/home)
env HOME=$T PYTHONPATH=$R/main/src $R/main/.venv/bin/python -m freefall.cli serve --port 8791 --provider "$provider" --decider local --runs-dir $T/runs > $R/brain.log 2>&1 &
echo "When $R/brain.log says 'brain listening': $R/main/.venv/bin/python $R/run.py"
