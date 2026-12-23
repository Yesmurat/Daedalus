#!/bin/bash
# Runs ex_block through ORFS in the daedalus-orfs image, like asic/Makefile.
# Usage: MULDIV=1 run.sh <alukind 0-3> <nf> <clock period in ns> [tag]
# Results: asic/build/results/sky130hd/ex_block/k<alukind>_nf<nf>[_md]_p<ns>[_tag]/,
# log: asic/build/ex_<variant>.log
set -u

kind=$1
nf=$2
period=$3
tag=${4:+_$4}
root=$(cd "$(dirname "$0")/../../.." && pwd)
muldiv=${MULDIV:-0}
variant=k${kind}_nf${nf}$([ "$muldiv" != 0 ] && echo _md)_p${period}${tag}

docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp \
	-e CLOCK_PERIOD="$period" -e NF="$nf" -e ALUKIND="$kind" -e MULDIV="$muldiv" -e SETUP_SLACK_MARGIN \
	-v "$root":/work -w /OpenROAD-flow-scripts/flow daedalus-orfs \
	bash -c "source ../env.sh >/dev/null && make DESIGN_CONFIG=/work/bench/studies/ex_block/ex_block.mk \
	WORK_HOME=/work/asic/build FLOW_VARIANT=$variant finish" > "$root/asic/build/ex_$variant.log" 2>&1

echo "$variant exit $?"
