#!/bin/sh
# Goosy build wrapper: pure C from the Goose compiler, no handwritten C.
# -O2 with loop/SLP vectorization gives the best parser/scroll throughput.
# Unwind tables are omitted (no C++ exceptions/backtraces are used) and a
# dynamic list exports only the Wayland callback symbols resolved at runtime.
link=0
for a in "$@"; do
  case "$a" in
    *.o|*.a) link=1 ;;
  esac
done
OPT="-O2 -ftree-loop-vectorize -ftree-slp-vectorize -fno-stack-protector -march=native -fno-plt -fno-asynchronous-unwind-tables -fno-unwind-tables -ffunction-sections -fdata-sections -fno-ident -fmerge-all-constants"
if [ "$link" = 1 ]; then
  exec cc "$@" $OPT -Wl,--gc-sections -Wl,--dynamic-list=scripts/goosy.dynlist -Wl,--build-id=none -Wl,-O1 -s -Wl,--hash-style=gnu -Wl,--as-needed
else
  exec cc "$@" $OPT
fi
