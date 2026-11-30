#!/bin/sh
# Exercise the installed command and the Installer decision code on a disposable
# volume layout. No package installation or changes to system receipts occur.
set -eu
root=$(cd "$(dirname "$0")/../../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-installer-test.XXXXXX")
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
volume=$tmp/volume
prefix=$volume/usr/local/meh
entry=$volume/private/etc/paths.d/meh
mkdir -p "$volume/usr/local" "$volume/private/etc/paths.d" "$tmp/bin"
export PATH=$tmp/bin:$PATH RECEIPT_LOG=$tmp/receipt COMMAND_LINE_INSTALL=1
cat >"$tmp/bin/pkgutil" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >>"$RECEIPT_LOG"
STUB
chmod +x "$tmp/bin/pkgutil"
preinstall() { "$root/scripts/installer/preinstall" unused / "$volume"; }
place_payload() {
	mkdir -p "$prefix/bin" "$prefix/stdlib/runtime"
	install -m 755 "$root/scripts/uninstall-meh.sh" "$prefix/bin/meh-uninstall"
	printf '#!/bin/sh\nexit 99\n' > "$prefix/bin/mehc"
	chmod 755 "$prefix/bin/mehc"
	printf '{"latest":"%s"}\n' "$1" > "$prefix/stdlib/runtime/manifest.json"
	printf '/usr/local/meh/bin\n' > "$entry"
}
preinstall
place_payload v1.0.0
for next in v2.0.0 v2.0.0 v1.0.0; do
	touch "$prefix/obsolete"
	preinstall
	[ ! -e "$prefix/obsolete" ]
	place_payload "$next"
done
if "$prefix/bin/meh-uninstall" "$prefix"; then exit 1; fi
if "$prefix/bin/meh-uninstall" --force "$prefix/../meh"; then exit 1; fi
[ -x "$prefix/bin/mehc" ] && [ -f "$entry" ]
"$prefix/bin/meh-uninstall" --force "$prefix"
[ ! -e "$prefix" ] && [ ! -e "$entry" ]
grep -Fqx -- "--volume $volume --forget se.meh.compiler" "$RECEIPT_LOG"
mkdir "$prefix"
if preinstall; then exit 1; fi
rmdir "$prefix"
ln -s "$tmp/bin" "$prefix"
if preinstall; then exit 1; fi
[ -x "$tmp/bin/pkgutil" ]
rm "$prefix"
place_payload v1.0.0
printf 'another tool\n' > "$entry"
if preinstall; then exit 1; fi
"$prefix/bin/meh-uninstall" --force "$prefix"
[ "$(cat "$entry")" = 'another tool' ]
# Run the actual installation-check function in the system JavaScript engine.
sed -n '/function checkInstall()/,/^	}/p' "$root/scripts/installer/distribution.xml" |
	sed 's/@ARCH@/arm64/g; s/@TAG@/v2.0.0/g' > "$tmp/choice.js"
cat >> "$tmp/choice.js" <<'JS'
var my = {result:{}}, files = {}, plists = {}, arm = 1;
var system = {sysctl:function(){return arm}, files:{
	fileExistsAtPath:function(p){return !!files[p]},
	plistAtPath:function(p){return plists[p]}
}};
function run() {
	if (!checkInstall()) throw Error('fresh install');
	arm = 0;
	if (checkInstall() || my.result.type !== 'Fatal') throw Error('architecture');
	arm = 1;
	var p = '/usr/local/meh';
	files[p] = true;
	if (checkInstall() || my.result.type !== 'Fatal') throw Error('unrelated prefix');
	files[p+'/bin/mehc'] = files[p+'/bin/mob'] = true;
	if (checkInstall() || my.result.message.indexOf('version unknown') < 0) throw Error('legacy version');
	['v1.0.0','v2.0.0','v3.0.0'].forEach(function(old) {
		plists[p+'/InstallInfo.plist'] = {Version:old};
		if (checkInstall() || my.result.type !== 'Warning' || my.result.message.indexOf(old) < 0 ||
		    my.result.message.indexOf('v2.0.0') < 0) throw Error('replacement confirmation');
	});
}
JS
/usr/bin/osascript -l JavaScript "$tmp/choice.js"
echo 'installer: verified recognition, version prompts, native architecture, replacement, PATH and receipt cleanup'
