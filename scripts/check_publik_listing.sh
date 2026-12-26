#!/bin/bash
# Checks that Teachy's publik listing is public after a release.
# Usage: scripts/check_publik_listing.sh [version]
# Exits 1 (and says why) if https://publikhq.com/teachy.md is not served, or
# does not mention the version. release.sh runs it as a warning only.
set -u
URL="https://publikhq.com/teachy.md"
VERSION="${1:-}"

if ! BODY=$(curl -fsS --max-time 20 "$URL" 2>&1); then
    echo "WARNING: publik listing is NOT public: $URL failed ($BODY)" >&2
    echo "  Likely a hold. Open the publik dashboard, Teachy > Listing, and clear" >&2
    echo "  the hold. Holds appear one at a time, so re-run this check after each." >&2
    exit 1
fi
if [ -n "$VERSION" ] && ! printf '%s' "$BODY" | grep -qF "$VERSION"; then
    echo "WARNING: $URL is live but does not mention version $VERSION." >&2
    echo "  Check Teachy > Listing in the publik dashboard for a hold on this release." >&2
    exit 1
fi
echo "publik listing OK: $URL${VERSION:+ mentions $VERSION}"
