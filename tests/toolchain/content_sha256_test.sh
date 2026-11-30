#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler required}
stdlib=${2:-$root/stdlib}
case "$(uname -s)" in Darwin) platform=darwin ;; Linux) platform=linux ;; FreeBSD) platform=freebsd ;; NetBSD) platform=netbsd ;; OpenBSD) platform=openbsd ;; *) exit 0 ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-content-digest.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Digest artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
mkdir "$tmp/source"
cp "$root/tests/toolchain/fixtures/content_sha256.meh" "$tmp/source/main.meh"
cp "$root/mehc/platform/host/build_digest_$platform.meh" "$tmp/source/digest.meh"
{
	printf '@mod mehc\n@inc runtime\n'
	sed -e '/^@mod crypto$/d' -e 's/^\(.*rawStore8(.*\)$/unsafe { \1 }/' \
		"$root/stdlib/crypto/sha2_blocks.meh" "$root/stdlib/crypto/sha2_digest.meh"
} > "$tmp/source/portable.meh"
MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/source" --stdlib "$stdlib" --static-runtime --static-stdlib -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
"$tmp/check" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'Compiler SHA-256 matches portable digests and preserves input (91 checks)' "$tmp/run.log"
records=0
while read -r tag size offset sha224 sha256; do
	[ "$tag" = PORTABLE ] || continue
	LC_ALL=C awk -v size="$size" -v offset="$offset" 'BEGIN { for (i=offset; i<offset+size; i++) printf "%c", i%251 }' > "$tmp/input"
	for bits in 224 256; do
		want=$(shasum -a "$bits" "$tmp/input"); want=${want%% *}
		actual=$sha256; [ "$bits" != 224 ] || actual=$sha224
		[ "$actual" = "$want" ] || { printf 'Independent SHA-%s mismatch: size=%s offset=%s\n' "$bits" "$size" "$offset" >&2; exit 1; }
	done
	records=$((records+1))
done < "$tmp/run.log"
[ "$records" = 45 ]
printf 'Portable SHA-224/SHA-256 match independent digests for 45 boundary and offset cases\n'
