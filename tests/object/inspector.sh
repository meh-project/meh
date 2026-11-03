# Shared setup for shell symbol audits. Call after creating the test directory.
# MEH_OBJECT_INSPECTOR can reuse an inspector built by the enclosing test run.
build_object_inspector()
{
	object_inspector=${MEH_OBJECT_INSPECTOR:-$2/object-inspector}
	if [ -n "${MEH_OBJECT_INSPECTOR:-}" ]; then
		[ -x "$object_inspector" ] || { echo "object inspector missing: $object_inspector" >&2; return 1; }
		return
	fi
	. "$1/scripts/bootstrap-lib.sh"
	inspector_build_args=$(meh_compiler_build_args "$3")
	inspector_source="$2/inspector-source/main.meh"
	mkdir -p "$(dirname "$inspector_source")"
	cp "$1/tests/object/inspector/main.meh" "$inspector_source"
	MEH_CACHE_DIR="$2/inspector-cache" \
		taskpolicy -m 4096 "$3" build $inspector_build_args "$inspector_source" \
		--stdlib "$1/stdlib" \
		-o "$object_inspector" --force --workers 1 >"$2/inspector-build.log" 2>&1 || {
			cat "$2/inspector-build.log" >&2
			return 1
		}
}
