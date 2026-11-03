#!/bin/bash
set -euo pipefail

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT

MEH_CACHE_DIR="$tmpd/cache" "$compiler" build --stdlib "$root/stdlib" \
	"$root/tests/toolchain/x509_constraints.meh" -o "$tmpd/check" >"$tmpd/build.log" 2>&1 || { tail -80 "$tmpd/build.log"; exit 1; }

openssl req -x509 -newkey rsa:2048 -nodes -keyout "$tmpd/root.key" \
	-out "$tmpd/root.pem" -days 2 -subj /CN=Root \
	-addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign >/dev/null 2>&1
openssl req -new -newkey rsa:2048 -nodes -keyout "$tmpd/ca.key" \
	-out "$tmpd/ca.csr" -subj /CN=CA >/dev/null 2>&1
openssl req -new -newkey rsa:2048 -nodes -keyout "$tmpd/leaf.key" \
	-out "$tmpd/leaf.csr" -subj /CN=www.allowed.test >/dev/null 2>&1

issue()
{
	local name=$1 csr=$2 issuer=$3 key=$4
	shift 4
	openssl x509 -req -in "$tmpd/$csr.csr" -CA "$tmpd/$issuer.pem" \
		-CAkey "$tmpd/$key.key" -set_serial "$serial" -days 1 \
		-extfile <(printf '%s\n' "$@") -out "$tmpd/$name.pem" >/dev/null 2>&1
	serial=$((serial + 1))
	openssl x509 -in "$tmpd/$name.pem" -outform DER -out "$tmpd/$name.der"
}

check()
{
	local leaf=$1 expected=$2 chain=${3:-}
	local der_chain= openssl_chain= part
	for part in $chain; do
		der_chain="${der_chain:+$der_chain:}$tmpd/$part.der"
		openssl_chain="${openssl_chain:+$openssl_chain }$part"
	done
	X509_ROOT="$tmpd/root.der" X509_LEAF="$tmpd/$leaf.der" \
		X509_CHAIN="$der_chain" X509_EXPECT="$expected" "$tmpd/check"
	if [[ -n "$openssl_chain" ]]; then
		openssl verify -purpose sslserver -CAfile "$tmpd/root.pem" \
			-untrusted <(for part in $openssl_chain; do cat "$tmpd/$part.pem"; done) \
			"$tmpd/$leaf.pem" >"$tmpd/verify.log" 2>&1 && result=accept || result=reject
	else
		openssl verify -purpose sslserver -CAfile "$tmpd/root.pem" \
			"$tmpd/$leaf.pem" >"$tmpd/verify.log" 2>&1 && result=accept || result=reject
	fi
	if [[ "$expected" == accept && "$result" != accept ]] || [[ "$expected" != accept && "$result" == accept ]]; then
		cat "$tmpd/verify.log"; echo "OpenSSL disagreement: $leaf" >&2; exit 1
	fi
	echo "x509: $leaf $expected"
}

serial=2
openssl x509 -in "$tmpd/root.pem" -outform DER -out "$tmpd/root.der"
issue ca ca root root 'basicConstraints=critical,CA:TRUE,pathlen:0' \
	'keyUsage=critical,keyCertSign' \
	'nameConstraints=critical,permitted;DNS:allowed.test,excluded;DNS:blocked.allowed.test'
issue good leaf ca ca 'subjectAltName=DNS:www.allowed.test' 'extendedKeyUsage=serverAuth'
check good accept ca
issue bad-name leaf ca ca 'subjectAltName=DNS:blocked.allowed.test'
check bad-name reject ca
issue bad-suffix leaf ca ca 'subjectAltName=DNS:notallowed.test'
check bad-suffix reject ca
issue bad-extra-name leaf ca ca 'subjectAltName=DNS:www.allowed.test,DNS:outside.test'
check bad-extra-name reject ca
issue unknown leaf root root '1.2.3.4=critical,DER:05:00'
check unknown parse-error
issue malformed leaf root root 'basicConstraints=DER:0C:01:78'
check malformed parse-error

# A distinct subordinate CA is forbidden by the intermediate's pathlen:0.
openssl req -new -key "$tmpd/ca.key" -out "$tmpd/sub.csr" -subj /CN=SubCA >/dev/null 2>&1
issue sub sub ca ca 'basicConstraints=critical,CA:TRUE' 'keyUsage=critical,keyCertSign'
issue bad-path leaf sub ca 'subjectAltName=DNS:www.allowed.test'
check bad-path reject 'sub ca'

# Both issuers' permitted sets apply, even when the lower one is broader.
issue wide ca root root 'basicConstraints=critical,CA:TRUE,pathlen:2' \
	'keyUsage=critical,keyCertSign' 'nameConstraints=critical,permitted;DNS:narrow.allowed.test'
issue sub-wide sub wide ca 'basicConstraints=critical,CA:TRUE' \
	'keyUsage=critical,keyCertSign' 'nameConstraints=critical,permitted;DNS:allowed.test'
issue intersect-bad leaf sub-wide ca 'subjectAltName=DNS:www.allowed.test'
check intersect-bad reject 'sub-wide wide'
issue intersect-good leaf sub-wide ca 'subjectAltName=DNS:www.narrow.allowed.test'
check intersect-good accept 'sub-wide wide'
