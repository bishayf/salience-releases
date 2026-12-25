#!/bin/bash
# ONE MAPLE BUILD ON A GITHUB MAC (28 Nov 2026). Started only by hand, from a cloud session (qbank-capture tools/gh-mac.py), through
# .github/workflows/maple-build.yml. Freddy chose this route on 28 Nov 2026: "Yes, build on GitHub" (free Mac minutes for a public
# repo, his code kept private).
#
# THIS REPO AND ITS LOGS ARE PUBLIC. So this script prints only stage names, pass or fail, the build number and the zip's SHA-256.
# Every command's own output goes to a log that is sealed (maple/ci/seal.py) to the cloud session's public key. The app code
# arrives sealed to a key pair this run makes and keeps in its temporary folder, so nobody else can open it. No secret is used
# here: the app is signed ad hoc, with no update feed, exactly as App/build.sh does with no keys. Codemagic signs it afterwards
# (codemagic.yaml studying-sign-app, which takes only bytes listed in App/elsewhere.sha256 on main).
#
# Env: TAG (16 hex), REPLY_KEY (base64 of 32 bytes), WANT (the qbank-capture commit, 40 hex), GH_TOKEN (this run's own token).
# Exchange, all on branch claude/project-thread-jty5xc:
#   build/<TAG>/runner.pub      this run's public key, pushed first
#   build/<TAG>/source.sealed   pushed by the cloud session: a tar of commits.pack (every commit of the history, no files: the
#                               build number is the commit count) and studying.tgz (apps/studying at WANT)
#   build/<TAG>/out.sealed      pushed last, always: the log and the tour folder, sealed to REPLY_KEY
#   maple/Studying-<N>-unsigned.zip and .sha256   pushed when every check passed
set -uo pipefail
[[ "${TAG:-}" =~ ^[0-9a-f]{16}$ ]] || { echo "TAG must be 16 hex"; exit 2; }
[[ "${WANT:-}" =~ ^[0-9a-f]{40}$ ]] || { echo "WANT must be 40 hex"; exit 2; }
[[ "${REPLY_KEY:-}" =~ ^[A-Za-z0-9+/]{43}=$ ]] || { echo "REPLY_KEY must be base64 of 32 bytes"; exit 2; }
[ -n "${GH_TOKEN:-}" ] || { echo "no GH_TOKEN"; exit 2; }
BR=claude/project-thread-jty5xc
HERE="$(cd "$(dirname "$0")" && pwd)"
PY="$RUNNER_TEMP/mb/venv/bin/python3"
W="$RUNNER_TEMP/mb"; mkdir -p "$W/out"; chmod 700 "$W"
LOG="$W/out/log.txt"; : > "$LOG"
AUTH="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$GH_TOKEN" | base64 | tr -d '\n')"
unset GH_TOKEN   # the build's tests, packages and app never see the token in their environment (28 Nov review M1)
g() { git -c http.extraheader="$AUTH" -c user.name="maple-build" -c user.email="maple-build@users.noreply.github.com" "$@"; }
stage() { echo "== $(date -u +%H:%M:%S) $1"; echo "== $1" >> "$LOG"; }
run() { "$@" >> "$LOG" 2>&1; }

push() {   # commit what is staged in $W/x and push it; another push in between is taken in first
  ( cd "$W/x" && run g commit -q -m "$1" ) || return 1
  for i in 1 2 3 4 5; do
    ( cd "$W/x" && run g pull -q --rebase origin "$BR" && run g push -q origin "HEAD:$BR" ) && return 0
    sleep $((i * 3))
  done
  return 1
}

RESULT=failed
finish() {
  stage "seal the log and the tour for the cloud session"
  echo "result: $RESULT" >> "$LOG"
  [ -d "$W/src/apps/studying/App/build/tour" ] && cp -R "$W/src/apps/studying/App/build/tour" "$W/out/tour" 2>/dev/null
  [ -d "$W/src/apps/studying/App/build/sandbox" ] && cp -R "$W/src/apps/studying/App/build/sandbox" "$W/out/sandbox" 2>/dev/null
  tar -C "$W" -czf "$W/out.tgz" out 2>/dev/null
  # GitHub refuses a file over 100 MB, so a large tour keeps its text and drops its pictures (review L3)
  if [ "$(stat -f%z "$W/out.tgz" 2>/dev/null || echo 0)" -gt 90000000 ]; then
    echo "the tour pictures were left out: the log was too large" >> "$W/out/log.txt"
    tar -C "$W" --exclude '*.png' --exclude '*.jpg' --exclude '*.tiff' --exclude '*spindump*' -czf "$W/out.tgz" out 2>/dev/null
  fi
  mkdir -p "$W/x/build/$TAG"
  if "$PY" "$HERE/seal.py" seal "$REPLY_KEY" "$W/out.tgz" "$W/x/build/$TAG/out.sealed" 2>/dev/null; then
    ( cd "$W/x" && run g add "build/$TAG/out.sealed" ) && push "maple build $TAG: sealed log ($RESULT)" || echo "the sealed log could not be pushed"
  else
    echo "the log could not be sealed"
  fi
  rm -rf "$W/src" "$W/runner.key" "$W/source.tar" "$W/source.sealed"
  echo "result: $RESULT"
  [ "$RESULT" = ok ]; exit $?
}
fail() { echo "   failed: $1"; echo "failed: $1" >> "$LOG"; finish; }   # the reason goes in the sealed log too
step() { local name="$1"; shift; stage "$name"; "$@" >> "$LOG" 2>&1 || fail "$name"; }

stage "tools"
# The library that opens the app code, pinned by hash, wheels only (review L5). Hashes read from pypi.org on 28 Nov 2026. The runner's
# python3 was 3.15 on 28 Nov, so these are versions with wheels for 3.12 to 3.15 (the first run failed on cffi 1.17.1, which has none).
cat > "$W/req.txt" <<'REQ'
cryptography==50.0.2 \
  --hash=sha256:fa8f5efb344d6908a1ce62f4a24e2e5780f825d6f53f5f50ec5ffacac72936cb \
  --hash=sha256:edc3342adf8f697fc5f59c887a304356f147b397809440ed64e2fa6af2f50f37 \
  --hash=sha256:0ec5f09541743261e66e291b4a0cbf0fb2997aeaab6d9e9c740b9dba1b58d1c2
cffi==2.1.1 \
  --hash=sha256:f81b3b8f3d4e343550fa4baa0e479bba9f2d29ce9c2e9b51d1ce1718d7442fcf \
  --hash=sha256:19ee6127ee34de7d83ce3d371ebc5ed91addbdcc39f9ab15ce4eb35a4e534971 \
  --hash=sha256:661c298b4821edebead0c91edd2b00374d67ad7c5a1f7a91d4442633b79d6a72 \
  --hash=sha256:2ae64be792b8966f2c69538199728b290e34726562896df1e5dc8ffd8d8188e8
pycparser==3.12 \
  --hash=sha256:a076f3f489b39b43ed13563a1dafe42447445bec2e294154ec5c57fcdda4c85e
REQ
run python3 -m venv "$W/venv" && run "$W/venv/bin/pip" install -q --require-hashes --only-binary :all: -r "$W/req.txt" \
  || { echo "   failed: tools ($(python3 -V 2>&1))"; exit 1; }
PY="$W/venv/bin/python3"

stage "the exchange branch"
run g clone -q --depth 1 --branch "$BR" "https://github.com/$GITHUB_REPOSITORY" "$W/x" || { echo "   failed: clone"; exit 1; }
mkdir -p "$W/x/build/$TAG"
step "this run's key pair" "$PY" "$HERE/seal.py" keygen "$W/runner.key" "$W/x/build/$TAG/runner.pub"
( cd "$W/x" && run g add "build/$TAG/runner.pub" ) && push "maple build $TAG: runner key" || fail "push the key"
echo "runner key: $(cat "$W/x/build/$TAG/runner.pub")"

stage "wait for the sealed app code (15 minutes at most)"
got=0
for i in $(seq 1 90); do
  if run g -C "$W/x" fetch -q --depth 1 origin "$BR" && g -C "$W/x" cat-file -e "FETCH_HEAD:build/$TAG/source.sealed" 2>/dev/null; then
    g -C "$W/x" show "FETCH_HEAD:build/$TAG/source.sealed" > "$W/source.sealed" && got=1 && break
  fi
  sleep 10
done
[ "$got" = 1 ] || fail "no sealed app code came"

step "open the app code" "$PY" "$HERE/seal.py" open "$W/runner.key" "$W/source.sealed" "$W/source.tar"
rm -f "$W/runner.key"
step "unpack it" tar -C "$W" -xf "$W/source.tar" commits.pack studying.tgz
mkdir -p "$W/src"
# the release sandbox's real content, when the cloud session sent it: the public pack's data, the card list and the board boxes
if tar -tf "$W/source.tar" | grep -qx pack.tgz; then
  step "unpack the sandbox's pack" bash -c "tar -C '$W' -xf '$W/source.tar' pack.tgz && mkdir -p '$W/pack' && tar -C '$W/pack' -xzf '$W/pack.tgz'"
fi
step "the commits (no files) for the build number" bash -c "cd '$W/src' && git init -q && git index-pack --stdin < '$W/commits.pack' >/dev/null \
  && git update-ref refs/heads/main '$WANT' && git symbolic-ref HEAD refs/heads/main && test \"\$(git rev-parse HEAD)\" = '$WANT' \
  && test \"\$(git rev-parse --is-shallow-repository)\" = false && git rev-list --count HEAD >/dev/null"
step "the app's files at that commit" tar -C "$W/src" -xzf "$W/studying.tgz"
cd "$W/src"
COUNT="$(git rev-list --count HEAD)"; echo "build $COUNT from ${WANT:0:12}"

XC="$(ls -d /Applications/Xcode_16.4.app 2>/dev/null || ls -d /Applications/Xcode_16*.app 2>/dev/null | sort -V | tail -1)"
[ -n "$XC" ] || fail "no Xcode 16 on this runner: $(ls -d /Applications/Xcode*.app | xargs -n1 basename | tr '\n' ' ')"
echo "Xcode: $(basename "$XC")"   # codemagic.yaml pins 16.4: below Xcode 26, so the app keeps its designed look
step "select Xcode" sudo xcode-select -s "$XC/Contents/Developer"
export STUDYING_SWIFT_FLAGS=--disable-keychain
# The sandbox's own real-data tests (Sandbox*Tests) read their input from these variables and skip when it is absent. When the cloud session sent a
# pack, point them at it (sealed like the app code, never printed; the tests write counts and ids only), so the official build proves them and none skips.
if [ -d "$W/pack/data" ]; then
  export SIB_PACK="$W/pack/data" SIB_OUT="$W/sib-out.json"
  [ -d "$W/pack/data/pt-private/cmt" ] && export CMT_DIR="$W/pack/data/pt-private/cmt" CMT_WHOLE="$W/pack/data/pt-private/cmt"
  [ -f "$W/pack/data/pt-private/passtoronto/bank-passtoronto.json" ] && export PT_BANK="$W/pack/data/pt-private/passtoronto/bank-passtoronto.json" PT_READ_OUT="$W/pt-read-out.json" PICK_OUT="$W/pick-out.json"
  [ -f "$W/pack/data/test-env/ordering-config.json" ] && export PICK_CONFIG="$W/pack/data/test-env/ordering-config.json"
  [ -f "$W/pack/data/test-env/pm-concept-map.json" ] && export PICK_MAP="$W/pack/data/test-env/pm-concept-map.json"
  [ -f "$W/pack/data/test-env/hearted-ids.json" ] && export HEART_FILE="$W/pack/data/test-env/hearted-ids.json"
fi
step "the data layer's tests" bash -c "cd apps/studying/Core && swift test"
step "fetch Sparkle and check it is the pinned commit" bash -c "cd apps/studying/App && swift package resolve --disable-keychain \
  && grep -q '\"revision\" : \"eef1a539a373c1f1a320624b1130fc5de7b2e100\"' Package.resolved"
step "build Studying.app, ad hoc signed, no feed" env -u STUDYING_SIGN_ID -u STUDYING_RELEASE -u STUDYING_FEED_URL -u STUDYING_ED_PUBLIC apps/studying/App/build.sh
step "the app starts and shows its window" apps/studying/App/smoke.sh apps/studying/App/build/Studying.app
stage "the screenshot tour, then 45 seconds still on each of seven screens (checked below)"
run apps/studying/App/tour.sh apps/studying/App/build/Studying.app apps/studying/App/build/tour 45
stage "the release sandbox: a clean profile, each card in apps/studying/sandbox/cards.txt answered right and wrong, picture and boxes"
HAS_SANDBOX=0; [ -x apps/studying/App/sandbox.sh ] && HAS_SANDBOX=1   # a commit from before the sandbox is built as it was
SB_CARDS=apps/studying/sandbox/cards.txt; SB_DATA=""
[ -d "$W/pack/data" ] && SB_CARDS="$W/pack/cards.txt" && SB_DATA="$W/pack/data"
[ $HAS_SANDBOX = 1 ] && run apps/studying/App/sandbox.sh apps/studying/App/build/Studying.app apps/studying/App/build/sandbox "$SB_CARDS" $SB_DATA
step "updates install, a changed or wrongly signed update is refused (throwaway keys)" apps/studying/App/update-test.sh apps/studying/App/build/Studying.app apps/studying/App/build/update-test
SPARKLE="$(cd apps/studying/App && swift build -c release --arch arm64 --disable-keychain --show-bin-path 2>>"$LOG")/Sparkle.framework"
step "the zip holds no question data, key file or secret" apps/studying/App/scan-zip.sh apps/studying/App/build/Studying.zip "$SPARKLE"
step "size limits" apps/studying/App/size-check.sh apps/studying/App/build/Studying.app apps/studying/App/build/Studying.zip
N="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' apps/studying/App/build/Studying.app/Contents/Info.plist)"
[ "$N" = "$COUNT" ] || fail "the app says build $N, the commit count is $COUNT"
for f in tour.end idle.end save/save.end; do
  v="$(cat "apps/studying/App/build/tour/$f" 2>/dev/null || echo missing)"
  echo "tour $f: $v" >> "$LOG"   # its text can name app content, so only ok or failed is public (review L1)
  [ "$v" = ok ] && echo "tour $f: ok" || fail "tour $f"
done
if [ $HAS_SANDBOX = 1 ]; then
  v="$(cat apps/studying/App/build/sandbox/tour.end 2>/dev/null || echo missing)"
  echo "sandbox tour.end: $v" >> "$LOG"
  [ "$v" = ok ] && echo "sandbox tour.end: ok" || fail "sandbox tour.end"
fi

stage "put the unsigned zip in this repo"
cp apps/studying/App/build/Studying.zip "$W/x/maple/Studying-$N-unsigned.zip" 2>/dev/null || { mkdir -p "$W/x/maple" && cp apps/studying/App/build/Studying.zip "$W/x/maple/Studying-$N-unsigned.zip"; }
SHA="$(shasum -a 256 apps/studying/App/build/Studying.zip | cut -d' ' -f1)"
printf '%s  %s\n' "$SHA" "$WANT" > "$W/x/maple/Studying-$N-unsigned.zip.sha256"
( cd "$W/x" && run g add "maple/Studying-$N-unsigned.zip" "maple/Studying-$N-unsigned.zip.sha256" ) && push "maple build $N (${WANT:0:12}), unsigned, every check ok" \
  || fail "push the zip"
echo "zip: maple/Studying-$N-unsigned.zip sha256 $SHA at $(g -C "$W/x" rev-parse HEAD)" | tee -a "$LOG"
RESULT=ok
finish
