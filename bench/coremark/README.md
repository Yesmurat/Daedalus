# Vendored CoreMark

The `.c`/`.h` files here are unmodified copies of the benchmark's sources
from [eembc/coremark](https://github.com/eembc/coremark) (commit
`1f483d5b8316753a742cbf5590caf5bd0a4e4777`, May 2025): `coremark.h`,
`core_main.c`, `core_list_join.c`, `core_matrix.c`, `core_state.c`,
`core_util.c`. Apache-2.0 - see [LICENSE.md](LICENSE.md), which also
sets out how CoreMark results may be named and published.

The port to this SoC is in `../coremark-port/`, adapted from upstream's
`barebones/` template: `core_portme.h` (configuration), `core_portme.c`
(timing from the SoC's cycle timer, output through its UART) and
`ee_printf.c` (upstream's, with its UART stub replaced by the port's). See
`../Makefile` for how it's built and run.
