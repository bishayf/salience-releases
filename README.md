# salience-releases

Public files for Freddy's apps.

## maple/

- `maple/Studying-<build>-unsigned.zip`: Maple compiled from a qbank-capture commit, signed ad hoc, with no update feed. Code,
  Sparkle, fonts and the icon only (qbank-capture `apps/studying/App/scan-zip.sh` checks it). Codemagic signs these exact bytes
  afterwards, and only when their SHA-256 and commit are a line of `apps/studying/App/elsewhere.sha256` on qbank-capture main.
- `maple/ci/`: the build on a free GitHub Mac (`.github/workflows/maple-build.yml`), started by hand from a cloud session with
  qbank-capture `apps/studying/tools/gh-mac.py`. The app code never appears here in readable form: it is sent sealed to a key
  the run makes and keeps to itself, and the run's log is sealed to the cloud session's key (`maple/ci/seal.py`, `runner.sh`).
  No secret is stored in this repo or its settings.
