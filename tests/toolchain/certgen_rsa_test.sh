#!/bin/sh
# The historical RSA regression also covers ECDSA, Ed25519 and local-CA DER.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmpd=$(mktemp -d "${TMPDIR:-/tmp}/meh-certgen.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmpd"; else printf 'Certificate artefacts: %s\n' "$tmpd" >&2; fi; }
trap cleanup EXIT
limit=$(command -v gtimeout || command -v timeout)
run() { if ! "$@" > "$tmpd/command.log" 2>&1; then cat "$tmpd/command.log" >&2; exit 1; fi; }
# A caller may select one OpenSSL explicitly; otherwise compare installed
# OpenSSL 3 and 4. System LibreSSL is not an Ed25519 reference.
if [ "$#" -ge 3 ]; then shift 2; else
	set --
	for tool in /opt/homebrew/opt/openssl@3/bin/openssl /opt/homebrew/opt/openssl@4/bin/openssl; do
		if [ -x "$tool" ]; then set -- "$@" "$tool"; fi
	done
	if [ "$#" = 0 ]; then set -- openssl; fi
fi
for openssl in "$@"; do "$openssl" version; done
export MEH_CACHE_DIR="$tmpd/cache"
for backend in native llvm; do
	selected=; if [ "$backend" = llvm ]; then selected=llvm; fi
	run env MEH_BACKEND="$selected" "$limit" -k 5 600 "$compiler" build "$root/tests/toolchain/certgen_rsa.meh" --stdlib "$stdlib" --static-runtime --static-stdlib -o "$tmpd/test" --force
	run env MEH_CERTGEN_BASE="$tmpd/generated" "$limit" -k 5 300 "$tmpd/test"
	cat "$tmpd/command.log"
	case "$(uname -s)" in
		Darwin) permission=$(stat -f '%Lp' "$tmpd/generatedfiles.key") ;;
		*) permission=$(stat -c '%a' "$tmpd/generatedfiles.key") ;;
	esac
	[ "$permission" = 600 ]
	for openssl in "$@"; do
		for mode in 0 1 2 3 3.ca; do
			base="$tmpd/generated$mode"
			run "$openssl" x509 -inform DER -in "$base.der" -out "$base.crt"
			run "$openssl" pkey -inform DER -in "$base.key.der" -out "$base.key"
			run "$openssl" pkey -in "$base.key" -check -noout
			"$openssl" asn1parse -inform DER -in "$base.der" > "$tmpd/asn1"
			grep -Eq 'UTCTIME *:200101000000Z$' "$tmpd/asn1"
			grep -Eq 'GENERALIZEDTIME *:20991231235959Z$' "$tmpd/asn1"
			"$openssl" x509 -in "$base.crt" -noout -dates > "$tmpd/dates"
			grep -q 'notBefore=Jan  1 00:00:00 2020 GMT' "$tmpd/dates"
			grep -q 'notAfter=Dec 31 23:59:59 2099 GMT' "$tmpd/dates"
			"$openssl" x509 -in "$base.crt" -noout -text > "$tmpd/text"
			grep -q 'Version: 3 (0x2)' "$tmpd/text"
			grep -q 'X509v3 Basic Constraints: critical' "$tmpd/text"
			grep -q 'X509v3 Key Usage: critical' "$tmpd/text"
			"$openssl" x509 -in "$base.crt" -pubkey -noout > "$tmpd/public.pem"
			"$openssl" pkey -pubin -in "$tmpd/public.pem" -outform DER > "$tmpd/cert.pub.der"
			"$openssl" pkey -in "$base.key" -pubout -outform DER > "$tmpd/key.pub.der"
			cmp "$tmpd/cert.pub.der" "$tmpd/key.pub.der"
			if [ "$mode" != 3 ]; then
				run "$openssl" verify -check_ss_sig -attime 1893456000 -CAfile "$base.crt" "$base.crt"
			fi
		done
		run "$openssl" verify -purpose sslserver -attime 1893456000 -CAfile "$tmpd/generated3.ca.crt" "$tmpd/generated3.crt"
		if "$openssl" verify -check_ss_sig -attime 1893456000 -CAfile "$tmpd/generated2.crt" "$tmpd/generated3.crt" > "$tmpd/wrong-issuer.log" 2>&1; then
			printf 'Wrong issuer was accepted\n' >&2; exit 1
		fi
		printf '%s: all certificate modes passed with %s\n' "$backend" "$("$openssl" version)"
	done
done
