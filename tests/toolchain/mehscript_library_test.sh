#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
meh=${MEH_COMPILER:-${1:-}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/mehscript-library.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "mehscript_library_test: $*" >&2
	exit 1
}

[ -x "$meh" ] || fail "stage2 compiler not found: $meh"

# CTest seeds this check with stage 1, while script-lib is deliberately a
# self-hosted command. Build one temporary stage-2 compiler when necessary.
if ! "$meh" script-lib --help >/dev/null 2>&1; then
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/bootstrap-cache" "$meh" build "$root/mehc" \
			-o "$tmp/mehc" --force >"$tmp/bootstrap-output" 2>"$tmp/bootstrap-error" || {
			cat "$tmp/bootstrap-error" >&2
			fail "could not build stage2 compiler"
		}
	meh="$tmp/mehc"
fi

cat > "$tmp/script.meh" <<'EOF'
println("mehscript library smoke")
EOF

cat > "$tmp/extended.meh" <<'EOF'
println("argv {} {}", argv[0], argv[1])
exit(9)
EOF

cat > "$tmp/smoke.c" <<EOF
#include "mehscript.h"

#include <stdio.h>

int main(void) {
	mehscript_result invalid = {"invalid", "invalid", (void *)1, (void *)1};
	if (mehscript_run(NULL, NULL, &invalid) != MEHSCRIPT_INVALID_ARGUMENT ||
		invalid.output != NULL || invalid.error != NULL ||
		invalid.output_owner != NULL || invalid.error_owner != NULL) {
		return 1;
	}
	mehscript_result_free(&invalid);

	mehscript_result result;
	if (mehscript_run("$tmp/script.meh", "$root/stdlib", &result) != 0) {
		return 2;
	}
	if (result.error[0] != '\0') {
		fprintf(stderr, "%s\n", result.error);
		mehscript_result_free(&result);
		return 3;
	}
	printf("%s", result.output);
	mehscript_result_free(&result);

	const char *argv[] = {"one", "two"};
	mehscript_options options = {"$root/stdlib", argv, 2};
	mehscript_result_ex extended;
	if (mehscript_run_ex("$tmp/extended.meh", &options, &extended) != 0 ||
		extended.exit_status != 9 || extended.error[0] != '\0') {
		mehscript_result_ex_free(&extended);
		return 4;
	}
	printf("%s", extended.output);
	mehscript_result_ex_free(&extended);
	return 0;
}
EOF

MEH_SCRIPT_SOURCE="$root"  MEH_CACHE_DIR="$tmp/cache" \
	"$meh" script-lib --stdlib "$root/stdlib" -o "$tmp/libmehscript.a" --force \
		>"$tmp/build-output" 2>"$tmp/build-error" || {
	cat "$tmp/build-error" >&2
	fail "could not build libmehscript.a"
}
[ -f "$tmp/mehscript.h" ] || fail "script-lib did not emit mehscript.h"

libs="-lpthread -lm"
case $(uname -s) in
	Linux) libs="$libs -ldl" ;;
esac
${CC:-cc} -I"$tmp" "$tmp/smoke.c" "$tmp/libmehscript.a" $libs -o "$tmp/smoke" \
	2>"$tmp/link-error" || {
	cat "$tmp/link-error" >&2
	fail "could not link a C consumer"
}
"$tmp/smoke" >"$tmp/output" 2>"$tmp/error" || {
	cat "$tmp/error" >&2
	fail "linked C consumer failed"
}
cat > "$tmp/expected" <<'EOF'
mehscript library smoke
argv one two
EOF
cmp "$tmp/expected" "$tmp/output" || fail "C consumer output differs"

echo "mehscript_library_test: ok"
