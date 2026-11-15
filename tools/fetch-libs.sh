#!/usr/bin/env bash
# Holt die Bibliotheken für die lokale Entwicklung in die Libs-Ordner der Addons.
# Entspricht den externals in .pkgmeta; beide Stellen zusammen ändern.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
ace3_url="https://github.com/WoWUIDev/Ace3"

# Neuester Release-Tag von Ace3 (wie "tag: latest" im Packager)
tag="$(git ls-remote --tags --refs --sort=-v:refname "$ace3_url" 'Release-r*' \
	| head -n 1 | sed 's#.*refs/tags/##')"
if [ -z "$tag" ]; then
	echo "Konnte keinen Ace3-Release-Tag finden." >&2
	exit 1
fi
echo "Ace3 $tag"

for addon in ForeverUI ForeverUI_Options; do
	target="$root/$addon/Libs/Ace3"
	rm -rf "$target"
	git clone --quiet --depth 1 --branch "$tag" "$ace3_url" "$target" 2>/dev/null
	rm -rf "$target/.git" "$target/tests"
	echo "  -> $addon/Libs/Ace3"
done

# LibEditMode: neuester Stand des Standard-Branches (wie in .pkgmeta, dort steht der Grund).
# Nur der Kern bettet sie ein. Lizenz (LICENSE.txt) muss mitkommen; Tests und Hilfsskripte
# dürfen laut Lizenz entfernt werden.
lem_url="https://github.com/p3lim-wow/LibEditMode"
target="$root/ForeverUI/Libs/LibEditMode"
rm -rf "$target"
git clone --quiet --depth 1 "$lem_url" "$target" 2>/dev/null
echo "LibEditMode $(git -C "$target" log -1 --format='%h %cs')"
rm -rf "$target/.git" "$target/.github" "$target/tests" "$target/utils"
echo "  -> ForeverUI/Libs/LibEditMode"
