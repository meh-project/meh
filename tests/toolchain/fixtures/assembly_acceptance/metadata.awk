# Convert readobj records to stable one-line entries. Preserve the symbol
# binding and value, section flags and alignment, relocation fields and group
# membership. Discard file layout and assembler-generated mapping labels.
function trim(line) {
	sub(/^[[:space:]]+/, "", line)
	sub(/[[:space:]]+$/, "", line)
	return line
}
function field(line) {
	sub(/^[^:]+:[[:space:]]*/, "", line)
	sub(/[[:space:]]+\([^()]*\)$/, "", line)
	return line
}
/^Sections \[/ { part = "section"; next }
/^Symbols \[/ { part = "symbol"; next }
/^Relocations \[/ { part = "relocation"; next }
/^Groups \{/ { part = "group"; next }
part == "group" && /^}/ { part = ""; next }
/^]/ { part = ""; next }
{
	line = trim($0)
	if (part == "relocation") {
		if (line ~ /^Section /) {
			sub(/^Section (\([0-9]+\) )?/, "", line)
			sub(/ \{$/, "", line)
			section = line
		}
		if (line ~ /^0x/) {
			# LLVM marks eligible GOT loads for optional linker relaxation.
			sub(/ R_X86_64_REX_GOTPCRELX /, " R_X86_64_GOTPCREL ", line)
			print "relocation", section, line
		}
		next
	}
	if (part == "group") {
		if (line == "Group {") record = ""
		if (line == "}") print "group", record
		if (line ~ /^(Type|Signature):/) record = record " " line
		if (line ~ /^\./) {
			sub(/[[:space:]]+\([0-9]+\)$/, "", line)
			record = record " " line
		}
		next
	}
	if (line == "Section {" || line == "Symbol {") { name = ""; record = ""; next }
	if (line ~ /^Name:/) { name = field(line); next }
	if (line == "}") {
		if (name == "" || name ~ /^\([0-9]+\)$|^\$[adtx]([.]|$)|^ltmp[0-9]+$|^\.L/)
			next
		if (part == "section" && name ~ /^\.(strtab|shstrtab|symtab|rela?\.)/)
			next
		if (part != "") print part, name, record
		next
	}
	if (part == "section" && line ~ /^(Segment|Type|Flags|Attributes|Size|Alignment|AddressAlignment|EntrySize):?([[:space:]]|$)/)
		record = record " " line
	if (part == "symbol" && line ~ /^(Binding|Type|Section|Value|Size|Other|Flags|RefType):?([[:space:]]|$)|^Extern$/) {
		if (line ~ /^Section:/) line = "Section: " field(line)
		record = record " " line
	}
}
