#!/usr/bin/env bash
# Holt die Bibliotheken für die lokale Entwicklung in die Libs-Ordner der Addons.
# Entspricht den externals in .pkgmeta; beide Stellen zusammen ändern.
#
#   tools/fetch-libs.sh         alles (Bibliotheken und Gehkarten des Navis)
#   tools/fetch-libs.sh libs    nur die Bibliotheken
#   tools/fetch-libs.sh nav     nur die Gehkarten des Navis
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
what="${1:-all}"

# Gehkarten des Navis: Ordner Nav/ aus Shortest Path Forever (rund 23 MB, GPL-3.0-or-later) für das
# nachladbare Addon ForeverUI_Navi_Nav. Wie das external "ForeverUI_Navi_Nav/Nav" in .pkgmeta:
# gleicher Tag, nur dieser Unterordner (sparse checkout). Ein vorhandener Stand mit gleichem Tag
# wird nicht erneut geladen.
fetch_nav() {
	local nav_url="https://github.com/cjber/shortest-path-forever"
	local nav_tag="v1.43.14"
	local target="$root/ForeverUI_Navi_Nav/Nav"
	if [ -f "$target/.fui-version" ] && [ "$(cat "$target/.fui-version")" = "$nav_tag" ]; then
		echo "Gehkarten $nav_tag sind schon da."
		return
	fi
	local tmp
	tmp="$(mktemp -d)"
	git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$nav_tag" --filter=blob:none --sparse 		"$nav_url" "$tmp/spf"
	git -C "$tmp/spf" sparse-checkout set Nav
	rm -rf "$target"
	mkdir -p "$(dirname "$target")"
	mv "$tmp/spf/Nav" "$target"
	rm -rf "$tmp"
	echo "$nav_tag" > "$target/.fui-version"
	echo "Gehkarten $nav_tag ($(du -sh "$target" | cut -f1))"
	echo "  -> ForeverUI_Navi_Nav/Nav"
}

if [ "$what" = "nav" ]; then
	fetch_nav
	exit 0
fi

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

if [ "$what" != "libs" ]; then
	fetch_nav
fi
