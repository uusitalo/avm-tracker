#!/bin/bash
# Send AVM Tracker to GitHub (github.com/uusitalo/avm-tracker):
#  • the source code and the web page (docs/ = https://uusitalo.github.io/avm-tracker/)
#  • a release vX.Y.Z with the source zip, when that version is not online yet (text = its CHANGELOG part)
# Double-click it. Needs GitHub's command line tool (brew install gh) – the first time it asks you to sign in.
cd "$(dirname "$0")" || exit 1
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
REPO="uusitalo/avm-tracker"
QUIET=0; [ "$1" = "--quiet" ] && QUIET=1
pause() { [ $QUIET = 0 ] && read -n 1 -p "Press a key to close."; }
command -v gh >/dev/null || { echo "Install GitHub's tool first:  brew install gh"; pause; exit 1; }
if ! gh auth status >/dev/null 2>&1; then
  [ $QUIET = 1 ] && { echo "Not signed in to GitHub."; exit 1; }
  gh auth login -h github.com -w || exit 1
fi
gh auth setup-git >/dev/null 2>&1
VER=$(grep -m1 'MARKETING_VERSION' project.yml | sed -E 's/.*"([0-9.]+)".*/\1/')
USER_NAME=$(gh api user -q .login); USER_ID=$(gh api user -q .id)
cat > .gitignore <<'GI'
.DS_Store
xcuserdata/
*.xcuserstate
build/
DerivedData/
*.zip
build-result.txt
GI
if [ ! -d .git ]; then
  git init -q -b main
fi
git add -A
git -c user.name="$USER_NAME" -c user.email="$USER_ID+$USER_NAME@users.noreply.github.com" commit -q -m "AVM Tracker $VER" 2>/dev/null
if ! gh repo view "$REPO" >/dev/null 2>&1; then
  echo "Making the GitHub repository $REPO…"
  gh repo create "$REPO" --public --description "Apple Watch + iPhone tracker for airsoft videos: heart rate, 10 Hz route, facing, wrist shots, rounds" --source . --remote origin --push || { pause; exit 1; }
else
  git remote get-url origin >/dev/null 2>&1 || git remote add origin "https://github.com/$REPO.git"
  git fetch -q origin 2>/dev/null
  git push -q -u origin main 2>/dev/null || git push -q -u --force-with-lease origin main
fi
# the web page from docs/
gh api "repos/$REPO/pages" >/dev/null 2>&1 || gh api -X POST "repos/$REPO/pages" -f "source[branch]=main" -f "source[path]=/docs" >/dev/null 2>&1
# the release
if ! gh release view "v$VER" --repo "$REPO" >/dev/null 2>&1; then
  ZIP="/tmp/AVMTracker-$VER.zip"; rm -f "$ZIP"
  git archive --format=zip --prefix=AVMTracker/ -o "$ZIP" HEAD
  awk -v v="$VER" '$0 ~ "^## "v" " {on=1; next} /^## / && on {exit} on' CHANGELOG.md > /tmp/notes-tracker.md
  gh release create "v$VER" "$ZIP" --repo "$REPO" --title "AVM Tracker $VER" --notes-file /tmp/notes-tracker.md >/dev/null && echo "Release v$VER is online."
fi
echo "AVM Tracker $VER: https://github.com/$REPO  ·  page: https://$USER_NAME.github.io/avm-tracker/"
echo "$(date '+%Y-%m-%d %H:%M') AVM Tracker $VER sent" >> "$HOME/Airsoft Video Machine/publish-github.log"
pause
