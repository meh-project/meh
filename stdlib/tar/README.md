# Tar archives

`@inc tar` reads POSIX ustar headers, GNU long names and link names, and PAX
`path`/`linkpath` overrides for the following entry. Other PAX attributes,
including size overrides, are not interpreted. Entry kinds distinguish regular
files, directories, symbolic links, hard links and other records.

Batch input and default streaming reads are bounded to 256 MiB;
`NewTarReaderLimit` selects a different streaming byte limit. Both readers cap
logical entries at 100,000 and names/link names at 4,096 bytes. Metadata records
do not consume logical entry slots; PAX payloads have a separate 1 MiB bound.
Numeric size/mode fields accept
non-negative octal or GNU base-256 values and reject malformed or overflowing
values. Header checksums, payload lengths and padding must be complete.
Readers stop at the first zero header block. Batch parsing also accepts an
archive ending exactly after a complete entry; streaming readers require an
end marker.

`NewTarWriter` emits regular-file ustar entries with names of 1–100 bytes,
without embedded NUL bytes, and payloads up to 256 MiB per entry. It handles
short writes and emits two zero blocks on close. Use POSIX permission bits for
entry modes.

`ExtractTar` and `ExtractTgz` require a fresh destination in a private,
caller-controlled filesystem tree. Extraction rejects absolute names, retained
`..` components, duplicate names and symlink targets that are absolute or
contain `..`. Hard links and device entries are skipped. Strip counts remove
leading components; negative counts behave as zero. Containment assumes no
concurrent filesystem tampering; extraction is not a descriptor-based sandbox.
Directory modes are applied after populating children, deepest first, so
read-only directories and directory headers following their children work.

Run the bounded Go-reference controls with:

```sh
sh tests/tar/boundaries_test.sh /path/to/mehc
```
