#!/bin/zsh
# Builds the app and opens it in demo mode (simulated office, no network).
# When several agents share the Mac wrap runs in `tools/ui-lock.sh acquire` ... `release`.
# Usage: tools/run-demo.sh [extra launch args, e.g. -select 3 -floor 2 -plan]
cd "${0:A:h}/.." || exit 1
xcodegen generate >/dev/null && \
xcodebuild -scheme Pantallas -destination 'platform=macOS' -derivedDataPath .build/dd build 2>&1 | grep -E "error:|BUILD" || exit 1
pkill -f "$PWD/.build/dd/Build/Products/Debug/Pantallas.app" 2>/dev/null; sleep 1
open -n .build/dd/Build/Products/Debug/Pantallas.app --args -demo -autosearch "$@"
