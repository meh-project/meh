.build_version macos, 15, 0
.text
Lentry:
leaq Ldata(%rip), %rax
retq
.data
Ldata:
.quad 123
.quad Lentry
.subsections_via_symbols
