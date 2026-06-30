#!/bin/zsh
set -u

ROOT="${0:A:h:h}"
cd "$ROOT"

./scripts/build-app.sh release
if [ $? -ne 0 ]; then
    echo "The app build failed."
    exit 1
fi

./scripts/build-dmg.sh --skip-app-build
status=$?

if [ $status -eq 0 ]; then
    echo
    echo "The DMG is ready at dist/CCNotify-0.1.0.dmg"
else
    echo
    echo "The DMG build failed (exit code $status)."
fi

exit $status
