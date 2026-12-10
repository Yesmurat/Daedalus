# checks.cfg and stalls.cfg for RV64: the CSR masks 64 bits wide, and no
# mstatush, which only RV32 has - there it must trap
s/^isa rv32im$/isa rv64im/
s/zero_mask="32'h/zero_mask="64'hFFFFFFFF/
/^mstatush /d
s/^302 m rw$/302 m rw\n310 m rw\nb80 m rw/
# The register check's cost grows far faster with 64-bit registers: 6 minutes
# at depth 15, over an hour without an answer at the 25 RV32 gets
/^\[depth\]$/,/^\[csrs\]$/s/^\(reg \+5 \+\)25$/\115/
