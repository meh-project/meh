#!/usr/bin/perl
# Canonicalise only a runtime wrapper's cache key in a complete C string.
use strict;
use warnings;
my ($path, $source, $require_source) = @ARGV;
die "usage: normalise-runtime-object.pl OBJECT EXPECTED_SOURCE [require-source]\n"
	unless @ARGV == 2 || (@ARGV == 3 && $require_source eq 'require-source');
die "invalid runtime wrapper source path\n"
	unless $source =~ m{\A(.*/runtime-static/)[0-9a-f]{8}(/meh_runtime_static\.meh)\z};
my ($prefix, $suffix) = ($1, $2);
my $key_length = length($source) - length($prefix) - length($suffix);
my $canonical = $prefix . ('0' x $key_length) . $suffix;
open my $fh, '<:raw', $path or die "read $path: $!\n";
local $/;
my $data = <$fh>;
close $fh or die "close $path: $!\n";
die "unsupported runtime Mach-O object\n" unless length($data) >= 32 &&
	substr($data, 0, 4) eq "\xcf\xfa\xed\xfe" &&
	unpack('V', substr($data, 4, 4)) == 0x100000c &&
	unpack('V', substr($data, 12, 4)) == 1;
my ($count, $command_bytes) = unpack('V2', substr($data, 16, 8));
my $command_end = 32 + $command_bytes;
die "invalid runtime load commands\n" if $command_end > length($data) || $count > $command_bytes / 8;
my ($at, $matches, $cstring_sections) = (32, 0, 0);
for (1 .. $count) {
	die "truncated runtime load command\n" if $at + 8 > $command_end;
	my ($command, $size) = unpack('V2', substr($data, $at, 8));
	die "invalid runtime load command size\n" if $size < 8 || $size > $command_end - $at;
	if ($command == 0x19) { # LC_SEGMENT_64
		die "truncated runtime segment\n" if $size < 72;
		my $sections = unpack('V', substr($data, $at + 64, 4));
		die "invalid runtime section table\n" unless $size == 72 + $sections * 80;
		for my $index (0 .. $sections - 1) {
			my $section = $at + 72 + $index * 80;
			my ($name, $segment) = unpack('Z16Z16', substr($data, $section, 32));
			next unless $name eq '__cstring' && $segment eq '__TEXT';
			die "duplicate runtime C-string section\n" if ++$cstring_sections > 1;
			my $length = unpack('Q<', substr($data, $section + 40, 8));
			my $offset = unpack('V', substr($data, $section + 48, 4));
			my $flags = unpack('V', substr($data, $section + 64, 4));
			die "invalid runtime C-string section\n" unless ($flags & 0xff) == 2 &&
				$offset >= $command_end && $offset <= length($data) && $length <= length($data) - $offset;
			my $strings = substr($data, $offset, $length);
			# Match a complete NUL-terminated string, never an instruction,
			# another diagnostic, or a suffix inside a longer filename.
			$matches += $strings =~ s{(?<![^\0])\Q$source\E\0}{$canonical . "\0"}ge;
			substr($data, $offset, $length, $strings);
		}
	}
	$at += $size;
}
die "invalid runtime command extent\n" unless $at == $command_end;
die "runtime wrapper source string missing\n" if $require_source && !$matches;
binmode STDOUT;
print $data or die "write normalised runtime object: $!\n";
