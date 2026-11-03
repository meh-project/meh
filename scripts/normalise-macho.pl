#!/usr/bin/perl
# Normalise only UUIDs after codesign has removed signing metadata.
use strict;
use warnings;
my ($mode, $path) = @ARGV;
open my $fh, '<:raw', $path or die "read $path: $!\n";
local $/;
my $data = <$fh>;
close $fh or die "close $path: $!\n";
die "unsupported Mach-O header\n" unless length($data) >= 32 && substr($data, 0, 4) eq "\xcf\xfa\xed\xfe";
my ($count, $bytes) = unpack('V2', substr($data, 16, 8));
my $end = 32 + $bytes;
die "invalid Mach-O load commands\n" if $end > length($data);
my ($offset, $uuids, $signed) = (32, 0, 0);
for (1 .. $count) {
	die "invalid Mach-O load command\n" if $offset + 8 > $end;
	my ($cmd, $size) = unpack('V2', substr($data, $offset, 8));
	die "invalid Mach-O load command size\n" if $size < 8 || $offset + $size > $end;
	if ($cmd == 0x1b) {
		die "invalid Mach-O UUID command\n" unless $size == 24;
		substr($data, $offset + 8, 16, "\0" x 16);
		$uuids++;
	}
	if ($cmd == 0x1d) {
		die "invalid Mach-O signature command\n" unless $size == 16;
		$signed++;
	}
	$offset += $size;
}
die "invalid Mach-O command extent\n" unless $offset == $end;
die "Mach-O UUID missing or duplicated\n" unless $uuids == 1;
if ($mode eq 'signature') {
	print "$signed\n";
} elsif ($mode eq 'uuid') {
	die "Mach-O signature was not removed\n" if $signed;
	binmode STDOUT;
	print $data or die "write normalised content: $!\n";
} else {
	die "unknown normalisation mode\n";
}
