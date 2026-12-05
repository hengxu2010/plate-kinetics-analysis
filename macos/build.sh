#!/bin/bash
# Builds "Plate Kinetics Analysis.app" for macOS 12 and later - one program for Intel and Apple chips - from the Swift
# sources here and the analysis page (the one page of the website and every program), and packs it:
#   bash build.sh <PlateKineticsAnalysis.html> [<out folder, default ./build>]
# Writes <out>/Plate Kinetics Analysis.app, <out>/PlateKineticsAnalysis-macOS.zip and <out>/PlateKineticsAnalysis-macOS.zip.sha256.
# The version is the page's (<meta name="application-version" content="vX.Y.Z">): one number for the page and the programs.
# Needs a Mac with Xcode or its command line tools (GitHub's Mac machines have them). The program is signed "ad hoc" (as
# every program for Apple chips must be at least): no Apple developer signature, so macOS asks once before it opens it.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
page="${1:?give the path of PlateKineticsAnalysis.html}"
out="${2:-$here/build}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
version="$(grep -o '<meta name="application-version" content="v[0-9][0-9.]*"' "$page" | head -1 | sed -E 's/.*"v([0-9.]+)"/\1/')"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then echo "no version in $page"; exit 1; fi
app="$out/Plate Kinetics Analysis.app"
work="$out/work"
rm -rf "$app" "$work"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/web" "$work"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
echo "Swift: $(xcrun swiftc --version 2>&1 | head -1)"

# A compile step: its errors shown, and on GitHub also as annotations of the run (anybody can read those of a public
# repository, without signing in), at most 10.
compile() {
  local name="$1"; shift
  local log="$work/$name.log"
  if ! "$@" > "$log" 2>&1; then
    cat "$log"
    if [ -n "${GITHUB_ACTIONS:-}" ]; then
      local folder="Sources"
      [ "$name" = "make-icon" ] && folder="tools"
      { grep -E ':[0-9]+:[0-9]+: error: ' "$log" || true; } | sort -u | head -10 |
        sed -E "s#^(.*/)?([^/:]+):([0-9]+):([0-9]+): error: (.*)\$#::error file=macos/$folder/\\2,line=\\3,col=\\4::\\2:\\3: \\5#"
      echo "::error::$name: $({ grep -cE ': error: ' "$log" || true; }) errors"
    fi
    exit 1
  fi
  echo "$name: $(grep -cE ': warning: ' "$log" || true) warnings"
}

# the program, for each kind of chip, then both in one file
for arch in arm64 x86_64; do
  compile "swiftc-$arch" xcrun swiftc -O -swift-version 5 -parse-as-library -target "$arch-apple-macos12.0" -sdk "$sdk" \
    -module-name PlateKineticsAnalysis -o "$work/PlateKineticsAnalysis-$arch" "$here"/Sources/*.swift
done
lipo -create "$work/PlateKineticsAnalysis-arm64" "$work/PlateKineticsAnalysis-x86_64" -output "$app/Contents/MacOS/PlateKineticsAnalysis"
lipo -info "$app/Contents/MacOS/PlateKineticsAnalysis"

# what it carries: its description, the bridge to the page, the page, its names in Chinese and English, the icon
sed "s/@VERSION@/$version/g" "$here/Resources/Info.plist" > "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
printf 'APPL????' > "$app/Contents/PkgInfo"
cp "$here/Resources/bridge.js" "$app/Contents/Resources/"
cp "$page" "$app/Contents/Resources/web/PlateKineticsAnalysis.html"
for lang in en zh-Hans; do
  mkdir -p "$app/Contents/Resources/$lang.lproj"
  cp "$here/Resources/$lang.lproj/InfoPlist.strings" "$app/Contents/Resources/$lang.lproj/"
  plutil -lint "$app/Contents/Resources/$lang.lproj/InfoPlist.strings"
done
cp "$here/LICENSE" "$app/Contents/Resources/LICENSE.txt"
compile "make-icon" xcrun swiftc -O -sdk "$sdk" -o "$work/make-icon" "$here/tools/make-icon.swift"
"$work/make-icon" "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"

# signed ad hoc, checked, packed (ditto keeps what a Mac program needs in a zip)
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
rm -f "$out/PlateKineticsAnalysis-macOS.zip" "$out/PlateKineticsAnalysis-macOS.zip.sha256"
(cd "$out" && ditto -c -k --sequesterRsrc --keepParent "Plate Kinetics Analysis.app" "PlateKineticsAnalysis-macOS.zip")
(cd "$out" && shasum -a 256 "PlateKineticsAnalysis-macOS.zip" > "PlateKineticsAnalysis-macOS.zip.sha256")
rm -rf "$work"
echo "built: $app (version $version, $(du -sh "$app" | cut -f1))"
cat "$out/PlateKineticsAnalysis-macOS.zip.sha256"
