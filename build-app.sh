#!/bin/bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  printf '%s\n' 'Building the .app requires a Mac with Xcode or Xcode Command Line Tools.' >&2
  exit 1
fi

if ! xcrun --find swift >/dev/null 2>&1; then
  printf '%s\n' 'Swift was not found. Install Xcode Command Line Tools: xcode-select --install' >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$root"
if [[ "${1:-}" != "--skip-tests" ]]; then
  xcrun swift test
fi
xcrun swift build -c release --product EVEProfileStudio
bin_dir="$(xcrun swift build -c release --show-bin-path)"
mkdir -p "$root/dist"
staging="$(mktemp -d "$root/dist/.stage.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT

name="EVE Profile Studio.app"
app="$staging/$name"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin_dir/EVEProfileStudio" "$app/Contents/MacOS/EVEProfileStudio"
install -m 644 "$root/Resources/Info.plist" "$app/Contents/Info.plist"
install -m 644 "$root/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
install -m 644 "$root/LICENSE" "$app/Contents/Resources/LICENSE"
cp -R "$root/Sources/BundleCore/Resources/ru.lproj" "$app/Contents/Resources/"
cp -R "$root/Sources/BundleCore/Resources/DemoPortraits" "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

destination="$root/dist/$name"
if [[ -e "$destination" ]]; then
  mv "$destination" "$staging/previous.app"
fi
if ! mv "$app" "$destination"; then
  if [[ -e "$staging/previous.app" ]]; then mv "$staging/previous.app" "$destination"; fi
  exit 1
fi
printf '\nBuilt: %s\nLaunch: open "%s"\n' "$destination" "$destination"
