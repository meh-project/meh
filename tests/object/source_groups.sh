# Copy one named fixture and its explicit local imports into a source group.
# Foreign controls stay outside this group and are compiled by their drivers.
object_test_source() (
	set -eu
	fixture=$1
	group=$2
	shift 2
	mkdir -p "$group"
	cp "$fixture" "$group/main.meh"
	for imported in "$@"; do cp -R "$imported" "$group/"; done
	printf '%s\n' "$group/main.meh"
)
