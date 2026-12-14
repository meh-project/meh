# Shared helpers for the distribution scripts. Builds the self-hosted Meh
# compiler (mehc) and stages its install as a single meh/ root containing
# bin/, lib/, docs/ and stdlib/.
# An existing mehc compiler is used to build the working
# compiler; the distribution ships the final self-hosted mehc. Sourced by
# dist-tarball.sh and dist-pkg.sh; not run directly.

set -eu

dist_scripts_dir="$(cd "$DIST_SCRIPTS_DIR" && pwd)"
dist_root="$(cd "$dist_scripts_dir/.." && pwd)"
SELFHOST_SCRIPTS_DIR="$dist_scripts_dir"
. "$dist_scripts_dir/selfhost-lib.sh"
dist_os="$(uname -s | tr '[:upper:]' '[:lower:]')"
dist_arch="$(uname -m)"
case "$dist_arch" in
	arm64) dist_arch=aarch64 ;;
	x86_64|amd64) dist_arch=x86_64 ;;
esac
dist_prefix="${MEH_PREFIX:-/usr/local/meh}"
dist_build_dir="${BUILD_DIR:-$dist_root/build/dist}"
dist_stage_dir="${STAGE_DIR:-$dist_root/build/dist/stage}"
if command -v gtar >/dev/null 2>&1; then
	dist_tar="$(command -v gtar)"
else
	dist_tar="$(command -v tar)"
fi

compiler_version() {
	compiler="$1"
	version="$("$compiler" version 2>/dev/null | sed -n '1s/^mehc (//; 1s/)$//p; 1s/^mehc //p')"
	if [ -z "$version" ]; then
		echo "error: final compiler did not report an embedded source version" >&2
		return 1
	fi
	printf '%s\n' "$version"
}

# Exercise a stage-2 compiler before it can enter a release or fixpoint
# comparison.  The smoke project is deliberately ordinary and is run from
# outside the checkout once a sibling stdlib has been assembled.
dist_smoke_stage2() (
	unset MEH_RUNTIME MEH_RUNTIME_LIB
	compiler="$1"
	smoke="$(mktemp -d)"
	log="$smoke/log"
	if ! printf '%s\n' 'fn answer() int64 { ret 42 }' 'fn main() { println(answer()) }' >"$smoke/main.meh"; then return 1; fi
	if ! "$compiler" check --stdlib "$dist_root/stdlib" "$smoke/main.meh" >"$log" 2>&1; then cat "$log" >&2; return 1; fi
	if ! "$compiler" build --stdlib "$dist_root/stdlib" "$smoke/main.meh" --opt=balanced -o "$smoke/app" --force >"$log" 2>&1; then cat "$log" >&2; return 1; fi
	if [ "$($smoke/app)" != "42" ]; then echo "error: stage-2 smoke executable returned the wrong value" >&2; return 1; fi
	mkdir -p "$smoke/project/scripts"
	printf '%s\n' '@inc mehk' '' 'fn targets()' '{' ' p = mehk.Project("example.invalid/smoke")' ' b = p.Binary("smoke")' ' b.Source("main.meh")' ' p.Document("README.md")' ' mehk.AddProject(p)' '}' >"$smoke/project/mehkfile"
	printf '%s\n' 'fn main() { println("smoke") }' >"$smoke/project/main.meh"
	printf '%s\n' '# smoke' >"$smoke/project/README.md"
	if ! "$compiler" install --stdlib "$dist_root/stdlib" --prefix "$smoke/prefix" "$smoke/project" --force >"$log" 2>&1; then cat "$log" >&2; return 1; fi
	if [ ! -x "$smoke/prefix/bin/smoke" ]; then echo "error: stage-2 smoke install missed its binary" >&2; return 1; fi
	if ! "$compiler" package --stdlib "$dist_root/stdlib" -o "$smoke/smoke.tgz" "$smoke/project" --force >"$log" 2>&1; then cat "$log" >&2; return 1; fi
	if [ ! -s "$smoke/smoke.tgz" ]; then echo "error: stage-2 smoke package is empty" >&2; return 1; fi
	mkdir -p "$smoke/installed/bin" "$smoke/installed/stdlib" "$smoke/outside"
	cp "$compiler" "$smoke/installed/bin/mehc"
	cp -R "$dist_root/stdlib/." "$smoke/installed/stdlib/"
	version="$(compiler_version "$compiler")"
	for module in "$smoke/installed/stdlib"/*; do
		[ -d "$module" ] || continue
		name="$(basename "$module")"
		printf '{\n  "name": "grimdork.net/stdlib/%s",\n  "latest": "%s"\n}\n' "$name" "$version" >"$module/manifest.json"
	done
	if ! (cd "$smoke/outside" && env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		"$smoke/installed/bin/mehc" check "$smoke/main.meh") >"$log" 2>&1; then cat "$log" >&2; return 1; fi
	rm -rf "$smoke"
)

# Builds the compiler and stages the install, leaving the meh root in
# $dist_root_dir and the version string in $dist_version.
#
# The distribution compiler is the self-hosted mehc. An existing mehc from
# MEHC or PATH builds the compiler and tools. The fixpoint check below is a
# mandatory release gate.
dist_build_stage() {
	builder="${MEHC:-}"
	if [ -z "$builder" ]; then builder="$(command -v mehc 2>/dev/null || true)"; fi
	if [ -z "$builder" ] || [ ! -x "$builder" ]; then
		echo "error: no mehc compiler found; install the standalone seed package or set MEHC" >&2
		exit 1
	fi
	mkdir -p "$dist_build_dir"
	dist_build_dir="$(cd "$dist_build_dir" && pwd -P)"
	dist_gate_dir="$(mktemp -d "$dist_build_dir/verification.XXXXXX")"
	echo "==> verifying self-hosting fixpoint"
	selfhost_verify "$dist_root" "$builder" "$dist_gate_dir"
	dist_stage_verified
}

# Stage the output of the successful gate in this release session.
dist_stage_verified() {
	mehc="$dist_gate_dir/second"
	dist_smoke_stage2 "$dist_gate_dir/first"
	dist_smoke_stage2 "$mehc"
	dist_version="$(compiler_version "$mehc")"
	cp "$mehc" "$dist_build_dir/mehc"
	dist_memory_started=$(date +%s)
	echo "==> running memory release gate"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		MEH_MEMORY_REPORT_DIR="$dist_gate_dir/memory-reports" \
		"$dist_root/tests/memory/run.sh" "$mehc" >"$dist_gate_dir/memory.log" 2>&1 || {
		cat "$dist_gate_dir/memory.log" >&2
		echo "error: memory gate failed after $(( $(date +%s) - dist_memory_started ))s; logs: $dist_gate_dir" >&2
		return 1
	}
	echo "timing: memory gate $(( $(date +%s) - dist_memory_started ))s" | tee "$dist_gate_dir/memory-timing.log"

	echo "==> building mob with the final mehc"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		"$mehc" build "$dist_root/tools/mob/main.meh" --stdlib "$dist_root/stdlib" -o "$dist_build_dir/mob" --force
	echo "==> building mehdoc with the final mehc"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		"$mehc" build "$dist_root/tools/mehdoc" --stdlib "$dist_root/stdlib" -o "$dist_build_dir/mehdoc" --force
	echo "==> building mehdep with the final mehc"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		"$mehc" build "$dist_root/tools/mehdep" --stdlib "$dist_root/stdlib" -o "$dist_build_dir/mehdep" --force
	echo "==> building mehprof with the final mehc"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		"$mehc" build "$dist_root/tools/mehprof" --stdlib "$dist_root/stdlib" -o "$dist_build_dir/mehprof" --force
	echo "==> building mehloc with the final mehc"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		"$mehc" build "$dist_root/tools/mehloc" --stdlib "$dist_root/stdlib" -o "$dist_build_dir/mehloc" --force
	echo "==> building mehlange with the final mehc"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		"$mehc" build "$dist_root/tools/mehlange" --static --stdlib "$dist_root/stdlib" -o "$dist_build_dir/mehlange" --force
	echo "==> building ms with the final mehc"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		"$mehc" build "$dist_root/tools/ms" --stdlib "$dist_root/stdlib" -o "$dist_build_dir/ms" --force

	echo "==> staging the install"
	rm -rf "$dist_stage_dir"
	mkdir -p "$dist_stage_dir"
	dist_root_dir="$dist_stage_dir$dist_prefix"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		"$mehc" install "$dist_root/mehc" --stdlib "$dist_root/stdlib" -o "$dist_build_dir/mehc" --prefix="$dist_root_dir" --force
	cp "$dist_build_dir/mob" "$dist_root_dir/bin/mob"
	cp "$dist_build_dir/mehdoc" "$dist_root_dir/bin/mehdoc"
	cp "$dist_build_dir/mehdep" "$dist_root_dir/bin/mehdep"
	cp "$dist_build_dir/mehprof" "$dist_root_dir/bin/mehprof"
	cp "$dist_build_dir/mehloc" "$dist_root_dir/bin/mehloc"
	cp "$dist_build_dir/mehlange" "$dist_root_dir/bin/mehlange"
	cp "$dist_build_dir/ms" "$dist_root_dir/bin/ms"
	mkdir -p "$dist_root_dir/docs"
	cp "$dist_root/docs/README.md" "$dist_root/docs/getting-started.md" \
		"$dist_root/docs/installation.md" "$dist_root_dir/docs/"
	# mehc install provides no uninstaller.
	cp "$dist_root/scripts/uninstall-meh.sh" "$dist_root_dir/bin/meh-uninstall"
	chmod +x "$dist_root_dir/bin/meh-uninstall"
	selfhost_compare "$mehc" "$dist_root_dir/bin/mehc" "$dist_gate_dir"
	echo "verification logs: $dist_gate_dir"
}

# Resolves a codesigning identity for the given kind ("application" or
# "installer"). The MEH_SIGNING_IDENTITY / MEH_INSTALLER_IDENTITY overrides win;
# otherwise the single matching Developer ID identity in the keychain is used.
# Prints the identity name, or nothing when none is available, in which case
# callers skip signing and ship unsigned.
dist_resolve_identity() {
	kind="$1"
	if [ "$kind" = "installer" ]; then
		override="${MEH_INSTALLER_IDENTITY:-}"
	else
		override="${MEH_SIGNING_IDENTITY:-}"
	fi
	if [ -n "$override" ]; then
		echo "$override"
		return 0
	fi
	substring="Developer ID Application"
	if [ "$kind" = "installer" ]; then
		substring="Developer ID Installer"
	fi
	lines="$(security find-identity -v -p codesigning 2>/dev/null | grep "$substring" || true)"
	count="$(printf '%s' "$lines" | grep -c "$substring" || true)"
	if [ "$count" = "1" ]; then
		printf '%s' "$lines" | sed -E 's/.*"([^"]+)".*/\1/'
	fi
}

# Codesigns a staged binary with the Developer ID Application identity when one
# resolves; otherwise prints a notice and leaves the binary unsigned.
dist_codesign_binary() {
	binary="$1"
	if [ "${MEH_SKIP_SIGNING:-0}" = "1" ]; then
		echo "  -> unsigned binary requested; leaving $binary unsigned" >&2
		return 0
	fi
	identity="$(dist_resolve_identity application)"
	if [ -z "$identity" ]; then
		if [ "${MEH_REQUIRE_SIGNING:-0}" = 1 ]; then
			echo "error: no Developer ID Application identity is available" >&2
			return 1
		fi
		echo "  -> no Developer ID Application identity; leaving $binary unsigned" >&2
		return 0
	fi
	echo "  -> codesigning $binary as $identity"
	entitlements=""
	case "$(basename "$binary")" in
		ms)
			if [ -f "scripts/installer/ms-entitlements.plist" ]; then
				entitlements="scripts/installer/ms-entitlements.plist"
			fi
			;;
	esac
	if [ -n "$entitlements" ]; then
		codesign --options runtime --entitlements "$entitlements" --force --sign "$identity" "$binary"
	else
		codesign --options runtime --force --sign "$identity" "$binary"
	fi
}

# Signs a built package with the Developer ID Installer identity when one
# resolves; leaves it unsigned otherwise. Rewrites the package in place.
dist_sign_pkg() {
	pkg="$1"
	if [ "${MEH_SKIP_SIGNING:-0}" = "1" ]; then
		echo "  -> unsigned package requested; leaving $pkg unsigned" >&2
		return 0
	fi
	identity="$(dist_resolve_identity installer)"
	if [ -z "$identity" ]; then
		if [ "${MEH_REQUIRE_SIGNING:-0}" = "1" ]; then
			echo "error: no Developer ID Installer identity is available" >&2
			return 1
		fi
		echo "  -> no Developer ID Installer identity; leaving $pkg unsigned" >&2
		return 0
	fi
	signed="${pkg%.pkg}-signed.pkg"
	echo "  -> signing $pkg as $identity"
	productsign --sign "$identity" "$pkg" "$signed"
	mv "$signed" "$pkg"
}

# Submits a signed package for notarization and staples the ticket. Runs only
# when the Apple notarization credentials are all present; otherwise it is a
# no-op so packaging still works before the credentials are configured.
dist_notarize_staple() {
	pkg="$1"
	if [ -z "${MEH_NOTARY_PROFILE:-}" ]; then
		[ "${MEH_REQUIRE_NOTARIZATION:-0}" != 1 ] || return 1
		return 0
	fi
	xcrun notarytool submit "$pkg" --keychain-profile "$MEH_NOTARY_PROFILE" --wait --timeout 20m
	echo "  -> stapling the notarization ticket"
	xcrun stapler staple "$pkg"
}

# Verifies that a package is signed for installation (spctl assesses it against
# the Developer ID Installer certificate) and, when notarized, that its ticket
# is stapled. Exit status is non-zero when either check fails.
dist_verify_pkg() {
	pkg="$1"
	echo "==> verifying $pkg"
	spctl -a -v --type install "$pkg"
	pkgutil --check-signature "$pkg"
	if [ -n "${MEH_NOTARY_PROFILE:-}" ]; then
		xcrun stapler validate "$pkg"
	fi
}

# Check the extracted compiler and its sibling stdlib from outside the checkout.
dist_smoke_shape() (
	meh_payload=$1
	cd "$2"
	unset MEH_STDLIB MEH_PATH MEH_RUNTIME MEH_RUNTIME_LIB
	printf 'fn main() { println("format smoke") }\n' | "$meh_payload/bin/mehc" shape -p - >formatted.meh || exit 1
	grep -Fq 'println("format smoke")' formatted.meh || return 1
	"$meh_payload/bin/mehc" shape --lint --check --stdlib "$meh_payload/stdlib" formatted.meh
)

# Package the stage built and validated in this process.
dist_package_tarball() {
	# A tarball has no package-level signature, so on macOS the compiler binary is
	# codesigned with the Developer ID Application identity so it reads as signed
	# when extracted. Leaving it unsigned just prints a notice.
	if [ "$dist_os" = "darwin" ]; then
		dist_codesign_binary "$dist_root_dir/bin/mehc"
		dist_codesign_binary "$dist_root_dir/bin/mob"
		dist_codesign_binary "$dist_root_dir/bin/mehdoc"
		dist_codesign_binary "$dist_root_dir/bin/mehdep"
		dist_codesign_binary "$dist_root_dir/bin/mehprof"
		dist_codesign_binary "$dist_root_dir/bin/mehloc"
		dist_codesign_binary "$dist_root_dir/bin/mehlange"
		dist_codesign_binary "$dist_root_dir/bin/ms"
	fi
	output="${TARBALL_OUTPUT:-${OUTPUT:-$dist_root/meh-$dist_version-$dist_os-$dist_arch.tar.gz}}"
	echo "==> packaging $output"
	"$dist_tar" -C "$dist_stage_dir" -czf "$output" .
	archive_check=$(mktemp -d "$dist_build_dir/tar-check.XXXXXX")
	"$dist_tar" -xzf "$output" -C "$archive_check"
	selfhost_compare "$dist_gate_dir/second" "$archive_check$dist_prefix/bin/mehc" "$dist_gate_dir"
	dist_smoke_shape "$archive_check$dist_prefix" "$archive_check"
	rm -rf "$archive_check"
	echo "done: $output"
}

dist_package_pkg() {
	echo "==> building the payload package"
	pkgbuild --root "$dist_root_dir" --install-location "$dist_prefix" \
		--identifier se.meh.compiler --version "$dist_version" \
		--scripts "$dist_root/scripts/pkg/payload" \
		"$dist_stage_dir/meh-payload.pkg"
	echo "==> building the replace package"
	pkgbuild --nopayload --identifier se.meh.replace --version "$dist_version" \
		--scripts "$dist_root/scripts/pkg/replace" \
		"$dist_stage_dir/replace-existing.pkg"
	echo "==> assembling the distribution"
	sed "s/@VERSION@/$dist_version/g; s|@PREFIX@|$dist_prefix|g" \
		"$dist_root/scripts/pkg/distribution.xml" \
		> "$dist_stage_dir/distribution.xml"
	output="${PKG_OUTPUT:-${OUTPUT:-$dist_root/meh-$dist_version.pkg}}"
	productbuild --distribution "$dist_stage_dir/distribution.xml" \
		--package-path "$dist_stage_dir" \
		"$output"
	echo "==> signing and notarizing the package"
	dist_sign_pkg "$output"
	dist_notarize_staple "$output"
	pkg_check=$(mktemp -d "$dist_build_dir/pkg-check.XXXXXX")
	pkgutil --expand-full "$output" "$pkg_check/expanded"
	selfhost_compare "$dist_gate_dir/second" "$pkg_check/expanded/meh-payload.pkg/Payload/bin/mehc" "$dist_gate_dir"
	dist_smoke_shape "$pkg_check/expanded/meh-payload.pkg/Payload" "$pkg_check"
	rm -rf "$pkg_check"
	echo "done: $output"
}
