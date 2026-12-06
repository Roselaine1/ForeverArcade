#!/bin/bash
# fetch the first ~160 KB (a few hundred tests) of each opcode file, both modes
op=$1
for m in n e; do
  f=$(printf "%02x" $op).$m.json
  cd "${SST65816:-.}"; [ -s "$f" ] || curl -s --max-time 120 -r 0-160000 -o "$f" "https://raw.githubusercontent.com/SingleStepTests/65816/main/v1/$f"
done
