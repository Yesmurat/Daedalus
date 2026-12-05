# OpenROAD-flow-scripts, pinned to the image this flow was brought up with,
# plus KLayout - which ORFS uses to merge the final GDS and to run sky130hd's
# DRC and LVS decks, but which its image doesn't include. Ubuntu's own
# package, from the image's base (Ubuntu 26.04).
FROM openroad/orfs@sha256:fa56ee28b3622d60f41a9265cf65c7c40998aa4702d8cf64ab94eb11e715a417

RUN apt-get update \
 && apt-get install -y --no-install-recommends klayout \
 && rm -rf /var/lib/apt/lists/*
