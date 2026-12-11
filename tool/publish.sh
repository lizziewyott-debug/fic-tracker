#!/usr/bin/env bash
# One command to publish a new Fic Tracker.
#
#   tool/publish.sh 0.6.0
#
# It sets the version in pubspec.yaml and in the app, writes a commit, makes the
# tag v0.6.0 and pushes both. GitHub then builds the signed APK and the Windows
# installer and puts them on the release. The keys are in GitHub secrets and are
# never on this computer.
#
# Notes for the release: put them in tool/release_notes/<version>.md before you
# run this. Without that file GitHub writes the notes from the commits.
set -euo pipefail

version="${1:-}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Give the version like this: tool/publish.sh 0.6.0" >&2
  exit 1
fi

cd "$(dirname "$0")/.."

old_code="$(sed -n 's/^version: [0-9.]*+\([0-9]*\)$/\1/p' pubspec.yaml)"
if [[ -z "$old_code" ]]; then
  echo "Could not read the build number from pubspec.yaml." >&2
  exit 1
fi
new_code=$((old_code + 1))

sed -i.bak -E "s/^version: .*/version: ${version}+${new_code}/" pubspec.yaml
sed -i.bak -E "s/^const String kAppVersion = '.*';/const String kAppVersion = '${version}';/" lib/main.dart
rm -f pubspec.yaml.bak lib/main.dart.bak
rm -rf tool/release_notes.bak

git add pubspec.yaml lib/main.dart
git commit -m "Version ${version}

Published by tool/publish.sh.

🤖 Generated with Codebuff
Co-Authored-By: Codebuff <noreply@codebuff.com>"
git tag "v${version}"
git push origin main
git push origin "v${version}"

echo
echo "Pushed tag v${version}. GitHub is building the APK and the installer."
echo "Watch it at https://github.com/lizziewyott-debug/fic-tracker/actions"
