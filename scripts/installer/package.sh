#!/bin/sh
# Build or independently verify a native Installer product from a checked archive.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mode=$1 tag=$2 arch=$3 archive=$4 output=$5
signed=no
if [ -n "${MEH_TEAM_ID:-}" ]; then
	case $MEH_TEAM_ID in *[!A-Z0-9]*) exit 2 ;; esac
	signed=yes
fi
case $arch in arm64|x86_64) ;; *) exit 2 ;; esac
case $mode in build|check) ;; *) exit 2 ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-installer.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
fail() { echo "$output: expected $*" >&2; exit 1; }
"$root/scripts/release-tool" compiler "$root" "$tag" darwin "$arch" "$archive" "$work/archive"
mkdir -p "$work/root/usr/local" "$work/root/private/etc/paths.d" "$work/scripts" "$work/resources"
prefix=$work/root/usr/local/meh
mv "$work/archive/meh" "$prefix"
install -m 755 "$root/scripts/uninstall-meh.sh" "$prefix/bin/meh-uninstall"
sed "s/@TAG@/$tag/g" "$root/scripts/installer/preinstall" > "$work/scripts/preinstall"
chmod 755 "$work/scripts/preinstall"
cp "$root/scripts/installer/postinstall" "$work/scripts/postinstall"
chmod 755 "$work/scripts/postinstall"
cp "$root/scripts/installer/meh.png" "$work/resources/"
printf '/usr/local/meh/bin\n' > "$work/root/private/etc/paths.d/meh"
plutil -create xml1 "$prefix/InstallInfo.plist"
plutil -insert Version -string "$tag" "$prefix/InstallInfo.plist"
sed -e "s/@TAG@/$tag/g" -e "s/@VERSION@/${tag#v}/g" -e "s/@ARCH@/$arch/g" "$root/scripts/installer/distribution.xml" > "$work/Distribution"
if [ "$mode" = build ] && [ ! -e "$output" ]; then
	if [ "$signed" = yes ]; then
		: "${MEH_SIGNING_IDENTITY:?expected Developer ID Application identity}" "${MEH_INSTALLER_IDENTITY:?expected Developer ID Installer identity}"
		for file in "$prefix"/bin/* "$prefix"/lib/*.dylib; do
			# The signed product authenticates the shell script. Code-sign each Mach-O.
			[ "$file" != "$prefix/bin/meh-uninstall" ] || continue
			if [ "$file" = "$prefix/bin/ms" ] && [ -f "$root/scripts/installer/ms-entitlements.plist" ]; then
				codesign --force --options runtime --entitlements "$root/scripts/installer/ms-entitlements.plist" --timestamp --sign "$MEH_SIGNING_IDENTITY" "$file"
			else
				codesign --force --options runtime --timestamp --sign "$MEH_SIGNING_IDENTITY" "$file"
			fi
		done
		pkgbuild --root "$work/root" --ownership recommended --install-location / --identifier se.meh.compiler --version "${tag#v}" --scripts "$work/scripts" "$work/compiler.pkg"
		productbuild --distribution "$work/Distribution" --resources "$work/resources" --package-path "$work" --sign "$MEH_INSTALLER_IDENTITY" "$work/product.pkg"
		xcrun notarytool submit "$work/product.pkg" --keychain-profile "${MEH_NOTARY_PROFILE:-Meh}" --wait --output-format plist > "$work/notary.plist"
		[ "$(plutil -extract status raw "$work/notary.plist")" = Accepted ] || fail 'Apple notarisation status Accepted'
		xcrun stapler staple "$work/product.pkg"
	else
		pkgbuild --root "$work/root" --ownership recommended --install-location / --identifier se.meh.compiler --version "${tag#v}" --scripts "$work/scripts" "$work/compiler.pkg"
		productbuild --distribution "$work/Distribution" --resources "$work/resources" --package-path "$work" "$work/product.pkg"
	fi
	pkg=$work/product.pkg
else
	pkg=$output
fi
if [ "$signed" = yes ]; then
	pkgutil --check-signature "$pkg" > "$work/signature" || fail 'valid Installer signature'
	grep -E "^[[:space:]]*1\. Developer ID Installer: .* \($MEH_TEAM_ID\)$" "$work/signature" >/dev/null || fail "Developer ID Installer team $MEH_TEAM_ID"
	xcrun stapler validate "$pkg" || fail 'a valid stapled ticket'
	spctl --assess --type install "$pkg" || fail 'Gatekeeper install acceptance'
fi
pkgutil --expand-full "$pkg" "$work/expanded"
expanded=$work/expanded/compiler.pkg
# Check the distribution, component, install root and privileged scripts before
# comparing the signed payload with the exact archive used for this target.
"$root/scripts/release-tool" product "$work/expanded" "$work/Distribution" "$tag"
cmp "$expanded/Scripts/preinstall" "$work/scripts/preinstall" || fail 'matching preinstall script'
cmp "$expanded/Scripts/postinstall" "$work/scripts/postinstall" || fail 'matching postinstall script'
actual=$expanded/Payload/usr/local/meh
"$root/scripts/release-tool" layout "$work/root" "$expanded/Payload"
if [ "$signed" = yes ]; then
	for file in "$actual"/bin/* "$actual"/lib/*.dylib; do
		# compare below verifies the installed script's exact bytes and mode.
		[ "$file" != "$actual/bin/meh-uninstall" ] || continue
		codesign --verify --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$MEH_TEAM_ID\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists" "$file" || fail "$file signed by $MEH_TEAM_ID"
		relative=${file#"$actual/"}
		original=$prefix/$relative
		# Apple's signer also changes __LINKEDIT alignment. Apply the same
		# ad-hoc signature to both disposable copies before stripping it.
		for copy in "$file" "$original"; do
			codesign --force --sign - --identifier net.meh.comparison "$copy"
			codesign --remove-signature "$copy"
		done
	done
fi
"$root/scripts/release-tool" compare "$work/root" "$expanded/Payload" || fail 'payload matching the compiler archive, installer metadata and PATH entry'
if [ "$pkg" != "$output" ]; then mv "$pkg" "$output"; fi
