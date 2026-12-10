#!/bin/bash
# (1.20.4) Double-click: puts your paid Apple Developer team into the AVM Tracker project,
# so it can be uploaded to TestFlight. Run it once; updates keep the setting.
cd "$(dirname "$0")"
echo "AVM Tracker – prepare for TestFlight"
echo
echo "Your Team ID: developer.apple.com › Account › Membership details (10 letters/digits)."
read -r -p "Team ID: " TEAM
TEAM=$(echo "$TEAM" | tr '[:lower:]' '[:upper:]' | tr -d ' ')
echo
echo "Bundle ID: press Enter to keep fi.osku.avmtracker."
echo "(If Xcode later says the ID 'is not available', run this again and type e.g. fi.uusitalo.avmtracker)"
read -r -p "Bundle ID [fi.osku.avmtracker]: " PREFIX
PREFIX=${PREFIX:-fi.osku.avmtracker}
printf "TEAM=%s\nPREFIX=%s\n" "$TEAM" "$PREFIX" > Config/Signing.txt
/usr/bin/python3 Config/apply_signing.py
echo
echo "Done. Close Xcode and open AVMTracker.xcodeproj again, then: Product › Archive."
read -r -p "Press Enter to close."
