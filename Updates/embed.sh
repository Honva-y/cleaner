#!/bin/bash
set -euo pipefail
app="$1"
plist="$app/Contents/Info.plist"
name=Yuge
mkdir -p "$app/Contents/Frameworks"
ditto .build/sparkle/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
cp .build/sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt"
plutil -replace SUFeedURL -string "https://raw.githubusercontent.com/Honva-y/app-updates/main/$name/appcast.xml" "$plist"
plutil -replace SUPublicEDKey -string '5RYEoJ5zcFLs596y5jEnbOt+tILkHxtMAjh7kpFnVa0=' "$plist"
plutil -replace SUScheduledCheckInterval -integer 86400 "$plist"
for option in SUEnableAutomaticChecks SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction CFBundleAllowMixedLocalizations; do
    plutil -replace "$option" -bool true "$plist"
done
plutil -replace SUAllowsAutomaticUpdates -bool false "$plist"
