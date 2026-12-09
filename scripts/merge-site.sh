#!/bin/sh
# Merge a freshly built tree into the published one, then index what is there.
#
#   ./scripts/merge-site.sh SITE TREE TOOL KEY [KEEP]
#
# Rules, in this order:
#   1. Old packages stay. A release that is gone from the project's latest
#      release is still downloadable by name and version, so a client can pin a
#      version or roll back.
#   2. For one package version only one pkgrel survives: when a rebuild of the
#      same version lands (0.2.0-r1 after 0.2.0-r0), the older file is removed,
#      because two files of one version would fight over the index entry.
#   3. At most KEEP versions of one package and platform stay (default 20). The
#      oldest go first and the run says so; GitHub Pages asks to stay small.
#   4. The index is built last, over everything that survives.

set -eu

SITE=${1:?site directory} TREE=${2:?tree directory} TOOL=${3:?apkbuild tool} KEY=${4:?signing key}
KEEP=${5:-${KEEP:-20}}

[ -d "$SITE" ] && [ -d "$TREE" ] || { echo "site or tree missing" >&2; exit 1; }

# New packages first, old ones untouched.
cp -a "$TREE/." "$SITE/"

for d in "$SITE"/linux/x86_64 "$SITE"/linux/arm64 "$SITE"/windows/x86_64; do
	[ -d "$d" ] || continue

	names=$(ls "$d"/*.apk 2>/dev/null | sed 's|.*/||' |
		sed 's|\.apk$||' | sed 's|-[^-]*-r[0-9][0-9]*$||' | sort -u)
	[ -n "$names" ] || continue

	for name in $names; do
		# One pkgrel per version: sorted by version, a file goes when the next
		# one carries the same version with a higher rel.
		prev=
		prevver=
		for f in $(ls "$d/$name"-*.apk | sort -V); do
			ver=$(basename "$f" .apk)
			ver=${ver#"$name"-}
			ver=${ver%-r*}
			if [ "$ver" = "$prevver" ]; then
				echo "dropping $prev (same version as $(basename "$f"))"
				rm -f "$prev"
			fi
			prev=$f
			prevver=$ver
		done

		# The cap: the oldest versions go, the newest KEEP stay.
		count=$(ls "$d/$name"-*.apk | wc -l)
		if [ "$count" -gt "$KEEP" ]; then
			drop=$((count - KEEP))
			for f in $(ls "$d/$name"-*.apk | sort -V | head -n "$drop"); do
				echo "pruning $(basename "$f") (kept the newest $KEEP)"
				rm -f "$f"
			done
		fi
	done

	set -- "$d"/*.apk
	[ -e "$1" ] || continue
	# The old index goes first: "apkbuild index" extends an index it finds beside
	# the output instead of rebuilding it, so an entry whose package was deleted
	# would stay and point at a file that is gone (found 09.12.2026, acmesh-c28s).
	rm -f "$d/APKINDEX.tar.gz"
	"$TOOL" apkbuild index -o "$d/APKINDEX.tar.gz" "$@" --key "$KEY"
done
