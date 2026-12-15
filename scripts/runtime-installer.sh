# write_runtime_installer embeds a library archive in a self-extracting
# installer specific to the platform and version.
write_runtime_installer()
{
	ext=$3
	archive=$4
	script_name=install-meh-runtime-$asset_version-$1-$2.sh
	script=$dist_dir/$script_name
	cat >"$script" <<HEADER
#!/bin/sh
# Install the shared Meh runtime and standard library for $1/$2.
#
# Generated from scripts/runtime-installer.sh by the package command.
#
#   sh $script_name
#   MEH_PREFIX=/opt/meh sh $script_name
#
# The matching archive is embedded below, so this script needs no download and
# no network. It installs both libraries into \$MEH_PREFIX/lib.
set -eu
platform='$1/$2'
library_extension='$ext'
HEADER
	cat >>"$script" <<'INSTALLER'
host_os=
host_arch=
case $(uname -s) in
Darwin) host_os=darwin ;;
Linux) host_os=linux ;;
FreeBSD) host_os=freebsd ;;
esac
case $(uname -m) in
arm64 | aarch64) host_arch=arm64 ;;
x86_64 | amd64) host_arch=x86_64 ;;
esac
if [ "${host_os:-unknown}/${host_arch:-unknown}" != "$platform" ]; then
	echo "error: this script installs the $platform libraries, but this machine reports ${host_os:-unknown}/${host_arch:-unknown}" >&2
	exit 1
fi

if [ ! -f "$0" ]; then
	echo "error: run this script from a file; reading it from a pipe loses the embedded archive" >&2
	exit 1
fi
payload=$(mktemp -d "${TMPDIR:-/tmp}/meh-runtime.XXXXXX")
trap 'rm -rf "$payload"' EXIT HUP INT TERM
sed -n '/^#--MEH-RUNTIME-ARCHIVE--$/,$p' "$0" | sed '1d' >"$payload/archive.b64"
if [ ! -s "$payload/archive.b64" ]; then
	echo "error: the embedded archive is missing from this script" >&2
	exit 1
fi
archive=$payload/archive.tgz
if base64 -d <"$payload/archive.b64" >"$archive" 2>/dev/null; then
	:
elif base64 -D <"$payload/archive.b64" >"$archive" 2>/dev/null; then
	:
elif tr -d '\n' <"$payload/archive.b64" | openssl base64 -d >"$archive" 2>/dev/null; then
	:
else
	echo "error: no base64 decoder found; this script needs base64 or openssl" >&2
	exit 1
fi

prefix=${MEH_PREFIX:-${PREFIX:-/usr/local/meh}}
if ! mkdir -p "$prefix"; then
	echo "error: could not create $prefix; run this script with sudo, or set MEH_PREFIX" >&2
	exit 1
fi
if ! tar -xzf "$archive" -C "$prefix"; then
	echo "error: could not unpack the shared Meh libraries into $prefix" >&2
	exit 1
fi
for library in libmeh_runtime libmeh_std libmeh_compress libmeh_net libmeh_toolchain libmeh_check libmeh_script
do
	if [ ! -f "$prefix/lib/$library.$library_extension" ]; then
		echo "error: $prefix/lib/$library.$library_extension is missing after install" >&2
		exit 1
	fi
	echo "installed $prefix/lib/$library.$library_extension"
done
case $host_os in
darwin) echo "run programs with DYLD_LIBRARY_PATH=$prefix/lib" ;;
*) echo "run programs with LD_LIBRARY_PATH=$prefix/lib" ;;
esac
# Stop before the embedded archive, which the shell would otherwise read as
# further commands.
exit 0
INSTALLER
	printf '%s\n' '#--MEH-RUNTIME-ARCHIVE--' >>"$script"
	if ! base64 <"$archive" >>"$script"; then
		echo "error: could not embed $archive in $script" >&2
		return 1
	fi
	chmod +x "$script"
}
