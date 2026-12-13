#!/bin/bash
# (1.26.1) Double-click: builds AVM Tracker and sends it to TestFlight – no clicking in Xcode.
#   1 = iPhone + Apple Watch app (with widgets)    2 = AVM Live (Apple TV)    3 = both
# Uses the Apple account signed in to Xcode (Xcode › Settings › Accounts) and the team in Config/Signing.txt.
# Afterwards App Store Connect processes the build (5–30 min); your development group gets it by itself,
# and builds added to the Friends group (public link) go to Apple's beta review.
cd "$(dirname "$0")" || exit 1
PROJ="AVMTracker.xcodeproj"
TEAM=$(grep -m1 '^TEAM=' Config/Signing.txt 2>/dev/null | cut -d= -f2)
[ -z "$TEAM" ] && TEAM=$(grep -m1 'DEVELOPMENT_TEAM = ' "$PROJ/project.pbxproj" | sed -E 's/.*= "?([A-Z0-9]+)"?;.*/\1/')
VER=$(grep -m1 'MARKETING_VERSION = ' "$PROJ/project.pbxproj" | sed -E 's/.*= "?([0-9.]+)"?;.*/\1/')
BUILD=$(grep -m1 'CURRENT_PROJECT_VERSION = ' "$PROJ/project.pbxproj" | sed -E 's/.*= "?([0-9]+)"?;.*/\1/')
pause() { read -n 1 -s -r -p "Press a key to close."; echo; }

# (1.34.2) App Store Connect API key: signs in by itself, no Xcode sign-in that expires.
#   ~/.appstoreconnect/private_keys/AuthKey_<KEYID>.p8   (the file Apple lets you download once)
#   ~/.appstoreconnect/issuer.txt                        (the Issuer ID shown above the keys list)
# Kept in your home folder, never inside the project. Without them the Xcode sign-in is used as before.
AUTH=()
KEYFILE=$(ls ~/.appstoreconnect/private_keys/AuthKey_*.p8 2>/dev/null | head -1)
ISSUER=$(grep -oiE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' ~/.appstoreconnect/issuer.txt 2>/dev/null | head -1)
[ -n "$KEYFILE" ] && [ -z "$ISSUER" ] && echo "⚠ ~/.appstoreconnect/issuer.txt has no Issuer ID in it (copy it from App Store Connect › Users and Access › Integrations)." 
if [ -n "$KEYFILE" ] && [ -n "$ISSUER" ]; then
  KEYID=$(basename "$KEYFILE" .p8); KEYID=${KEYID#AuthKey_}
  AUTH=(-authenticationKeyPath "$KEYFILE" -authenticationKeyID "$KEYID" -authenticationKeyIssuerID "$ISSUER")
  echo "Signing in with the App Store Connect API key $KEYID."
else
  echo "No API key found – using the Apple account signed in to Xcode."
fi

echo "AVM Tracker $VER (build $BUILD) → TestFlight   ·   team $TEAM"
echo
echo "  1  iPhone + Apple Watch"
echo "  2  AVM Live (Apple TV)"
echo "  3  Both"
read -r -p "Which [1]: " WHAT; WHAT=${WHAT:-1}
echo
echo "Build number: Enter keeps $BUILD. Apple refuses a number it already has – then type a bigger one."
read -r -p "Build number [$BUILD]: " B; B=${B:-$BUILD}


# a shared scheme for each app (Xcode makes them only on screen; xcodebuild needs the file)
scheme() {   # $1 target   $2 product
  local D="$PROJ/xcshareddata/xcschemes" F="$PROJ/xcshareddata/xcschemes/$1.xcscheme"
  local ID; ID=$(grep -m1 -E "^\s*[A-F0-9]{24} /\* $1 \*/ = \{" "$PROJ/project.pbxproj" | awk '{print $1}')
  [ -z "$ID" ] && return
  if [ -f "$F" ] && grep -q "$ID" "$F"; then return; fi
  mkdir -p "$D"
  cat > "$F" <<SC
<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "2600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "$ID" BuildableName = "$2" BlueprintName = "$1" ReferencedContainer = "container:AVMTracker.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <LaunchAction buildConfiguration = "Debug" launchStyle = "0">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "$ID" BuildableName = "$2" BlueprintName = "$1" ReferencedContainer = "container:AVMTracker.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
SC
}
scheme AVMTracker AVMTracker.app
scheme AVMLive AVMLive.app

mkdir -p build
cat > build/ExportOptions.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
  <key>testFlightInternalTestingOnly</key><false/>
</dict></plist>
PL

upload() {   # $1 scheme   $2 platform   $3 name
  local A="build/$1-$VER-$B.xcarchive" LOG="build/$1-$VER-$B.log"
  echo; echo "▶ $3: building (a few minutes)…"
  if ! xcodebuild archive -project "$PROJ" -scheme "$1" -configuration Release \
        -destination "generic/platform=$2" -archivePath "$A" \
        -allowProvisioningUpdates "${AUTH[@]}" CURRENT_PROJECT_VERSION="$B" > "$LOG" 2>&1; then
    echo "✗ $3: build failed. The last lines (whole log: $LOG):"; grep -E "error:|FAILED" "$LOG" | tail -15; return 1
  fi
  echo "▶ $3: uploading to App Store Connect…"
  if ! xcodebuild -exportArchive -archivePath "$A" -exportOptionsPlist build/ExportOptions.plist \
        -exportPath "build/export-$1" -allowProvisioningUpdates "${AUTH[@]}" >> "$LOG" 2>&1; then
    echo "✗ $3: upload failed (whole log: $LOG):"; grep -iE "error|already|bundle version" "$LOG" | tail -10; return 1
  fi
  echo "✓ $3 $VER ($B) uploaded."
}

OK=1
case "$WHAT" in
  1) upload AVMTracker iOS "iPhone + Watch" || OK=0 ;;
  2) upload AVMLive tvOS "AVM Live" || OK=0 ;;
  *) upload AVMTracker iOS "iPhone + Watch" || OK=0
     upload AVMLive tvOS "AVM Live" || OK=0 ;;
esac
echo
if [ $OK = 1 ]; then
  echo "Done. Apple emails you when the build is processed; then it is in TestFlight for your development group."
  [ "$B" != "$BUILD" ] && echo "(Uploaded as build $B; the project still says $BUILD.)"
  # (1.35.2) the iPhone + Watch build also goes to the Friends group (public link) and Apple's beta review by itself
  if [ -n "$KEYFILE" ] && [ -n "$ISSUER" ]; then
    echo; echo "Adding it to Friends (public link). This waits until Apple has processed the build (5–30 min) –"
    echo "keep this window open."
    if [ "$WHAT" != "2" ]; then
      python3 Config/add-to-friends.py "$B" "$VER" || echo "Add it by hand: App Store Connect › TestFlight › Friends › Builds › +"
    fi
    # (1.35.5) the Apple TV build goes to Friends too
    if [ "$WHAT" != "1" ]; then
      python3 Config/add-to-friends.py "$B" "$VER" TV_OS || echo "Add AVM Live by hand: App Store Connect › TestFlight › Friends › Builds › +"
    fi
  else
    echo "For the public link: App Store Connect › TestFlight › Friends › Builds › + (Apple reviews it)."
  fi
  open "https://appstoreconnect.apple.com/apps/6841773245/testflight"
else
  echo "Something failed – the lines above say what. If it is signing: open the project in Xcode once,"
  echo "check Xcode › Settings › Accounts is signed in (or set up the API key – see README), then run this again."
fi
pause
