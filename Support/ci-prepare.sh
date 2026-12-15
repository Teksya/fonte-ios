#!/bin/bash
# Prépare la compilation sur le Mac de GitHub : le Xcode le plus récent, les icônes (iPhone et montre)
# et le projet Xcode généré par XcodeGen (project.yml).
set -euo pipefail

XCODE=$(ls -d /Applications/Xcode_*.app | sort -V | tail -1)
echo "Xcode : $XCODE"
sudo xcode-select -s "$XCODE"
xcodebuild -version

brew install xcodegen

icon() { # dossier, plateforme
    mkdir -p "$1/AppIcon.appiconset"
    cp Resources/AppIcon.png "$1/AppIcon.appiconset/AppIcon.png"
    echo "{\"images\":[{\"filename\":\"AppIcon.png\",\"idiom\":\"universal\",\"platform\":\"$2\",\"size\":\"1024x1024\"}],\"info\":{\"author\":\"xcode\",\"version\":1}}" \
        > "$1/AppIcon.appiconset/Contents.json"
    echo '{"info":{"author":"xcode","version":1}}' > "$1/Contents.json"
}
icon build/Assets.xcassets ios
icon build/WatchAssets.xcassets watchos

xcodegen generate
