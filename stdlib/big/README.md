# Arbitrary-precision integers

`@inc big` provides signed `BigInt` values with little-endian 64-bit magnitudes.
`add`, `sub` and `mul` mutate their receiver; `div`, `mod`, `abs`, `gcd` and
modular operations return new values. Division truncates towards zero, so a
non-zero remainder has the dividend's sign. Division by zero exits with a
`big:` diagnostic.

`value.modPow(exponent, modulus)` accepts any signed base, a non-negative
exponent and a positive modulus. It returns a residue in `[0, modulus)`.
Negative exponents and non-positive moduli exit with a diagnostic; negative
exponents do not request a modular inverse.

`BigModInverse(value, modulus)` and `value.modInverse(modulus)` accept signed
values and require a positive modulus. They return a residue in `[0, modulus)`,
or an error for a non-positive modulus or non-coprime inputs. Modulus one
produces zero for both modular exponentiation and inversion.

`new Montgomery(modulus)` requires a positive odd modulus and snapshots its
value. Invalid moduli exit with a diagnostic. `Add`, `Sub` and `Mul` accept any
signed operands and return residues in `[0, modulus)`, preserving the operands.
Canonical operands use a path without division. Other inputs are reduced before
conversion to the context's fixed width.

Run the focused controls with:

```sh
mehc test tests/toolchain/bigpkg.meh
sh tests/toolchain/big_domain_test.sh /path/to/mehc
```
