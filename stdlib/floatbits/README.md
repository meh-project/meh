# Exact decimal floating-point bits

`@inc floatbits` supplies `Decimal64(text) uint64, error` for compiler and data
producers that need IEEE binary64 bits without an assembler or host floating-point
conversion. It uses `big` integer arithmetic, rounds to nearest with ties to even,
preserves signed zero, supports subnormals and returns signed infinity on overflow.

Input accepts an optional sign, decimal digits with an optional decimal point,
and an optional signed decimal exponent. At least one mantissa digit and, when
present, one exponent digit are required. `.5` and `1.` are accepted. Whitespace,
digit separators, hexadecimal forms and `inf`/`nan` words return errors. There is
no fixed significand length or exponent-digit limit; exponents beyond possible
digit-count cancellation saturate before expensive integer work.

Conversion forms an exact numerator/denominator, determines its binary exponent,
and rounds a quotient/remainder at the normal or subnormal significand scale.
No arithmetic on floating-point values participates in conversion.

```sh
sh tests/floatbits/decimal_test.sh /path/to/mehc
```

The controls compare both compiler backends with Go's `strconv.ParseFloat` and
Apple/LLVM assembler bytes. They cover signed zero, subnormals, decimal
perturbations around exact adjacent-value midpoints, overflow ties, random long
significands, extreme exponents, cancellation and malformed input. Assembler
spellings add a decimal point and remove redundant leading zeroes so integer or
octal tokenisation cannot change the value under comparison.
