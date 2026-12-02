#!/bin/sh
# Pull the latest code, regenerate the Xcode project and open it.
# Your bundle ID and team live in Config/Local.xcconfig, which this keeps.
set -e
cd "$(dirname "$0")/.."

# First run after setting the team by hand in Xcode: remember it.
if ! grep -qs '^DEVELOPMENT_TEAM *= *[A-Z0-9]' Config/Local.xcconfig && [ -f ScreenRelay.xcodeproj/project.pbxproj ]; then
  TEAM=$(grep -o 'DEVELOPMENT_TEAM = [A-Z0-9]*;' ScreenRelay.xcodeproj/project.pbxproj | head -1 | sed 's/DEVELOPMENT_TEAM = //; s/;//')
  if [ -n "$TEAM" ]; then
    echo "DEVELOPMENT_TEAM = $TEAM" >> Config/Local.xcconfig
    echo "Saved team $TEAM to Config/Local.xcconfig"
  fi
fi

git pull --ff-only
xcodegen generate
open ScreenRelay.xcodeproj
