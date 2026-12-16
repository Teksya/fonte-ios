#!/bin/bash
# Les notes de la version en cours, tirées de Resources/changelog.json (une ligne « - … » par nouveauté).
# Échoue si la version de Support/Info.plist n'a pas d'entrée, ou si project.yml n'a pas la même version :
# chaque envoi doit avoir ses nouveautés écrites pour les utilisateurs.
set -euo pipefail

version=$(plutil -extract CFBundleShortVersionString raw Support/Info.plist)
marketing=$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml)
if [ "$version" != "$marketing" ]; then
    echo "Version différente : Info.plist $version, project.yml $marketing" >&2
    exit 1
fi
notes=$(jq -r --arg v "$version" '.[] | select(.version == $v) | .items[] | "- " + .' Resources/changelog.json)
if [ -z "$notes" ]; then
    echo "Pas de nouveautés pour la version $version dans Resources/changelog.json" >&2
    exit 1
fi
echo "VERSION=$version"
printf '%s\n' "$notes"
