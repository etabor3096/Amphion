#!/usr/bin/env bash
# Writes ios/Config/GoogleSignIn.local.xcconfig from ios/App/GoogleService-Info.plist (P2-03), so Google sign-in can return
# to the app. Run it once after downloading the plist from the Firebase console, with Google turned on under
# Authentication > Sign-in method. Both files stay out of git (RC-06, OD-03). Nothing is printed from the plist.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
plist="$here/App/GoogleService-Info.plist"
out="$here/Config/GoogleSignIn.local.xcconfig"
[ -f "$plist" ] || { echo "No $plist. Download it from the Firebase console first." >&2; exit 1; }
if ! reversed="$(/usr/libexec/PlistBuddy -c 'Print :REVERSED_CLIENT_ID' "$plist" 2>/dev/null)"; then
  echo "The plist has no REVERSED_CLIENT_ID. Turn on Google sign-in in the Firebase console, then download the plist again." >&2
  exit 1
fi
printf '// Made by tools/google-sign-in-config.sh. Not in git.\nGOOGLE_REVERSED_CLIENT_ID = %s\n' "$reversed" > "$out"
echo "Wrote $out"
