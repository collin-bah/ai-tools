#!/usr/bin/env bash
# Maintainers only: run the public-safety check before every commit and push.
# End users never need this; setup.ps1 and setup.sh do not install hooks.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
chmod +x .githooks/* scripts/*.sh
git config core.hooksPath .githooks
echo "ok hooks core.hooksPath=.githooks (pre-commit scans staged files, pre-push scans history)"
[ -f local/denylist.txt ] || echo "note add confidential terms, one per line, to local/denylist.txt (gitignored)"
