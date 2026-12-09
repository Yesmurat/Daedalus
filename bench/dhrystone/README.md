# Dhrystone 2.1

Reinhold P. Weicker's Dhrystone benchmark, version 2.1 for C (1988),
unmodified: `dhry.h`, `dhry_1.c`, `dhry_2.c`, with the author's notes
`RATIONALE` (the measurement rules, published in SIGPLAN Notices 23,8) and
`README_C`.

Source: netlib's distribution of the author's files,
<https://www.netlib.org/benchmark/dhry-c> (a shell archive, sha256
`038a7e9169787125c3451a6c941f3aca5db2d2f3863871afcdce154ef17f4e3e`),
unpacked by parsing it, not by running it. It carries no license: the
author distributed it freely, and it has been redistributed that way since.

Our port is in `../dhrystone-port/`: it answers the run count Dhrystone
asks for, times it with the cycle counter, checks its final values, and
reports DMIPS/MHz. Built by the rules: each file compiled separately, no
inlining across them (`make -C bench dhrystone`).
