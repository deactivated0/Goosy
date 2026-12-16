#!/bin/sh
# Goosy build wrapper: pure C from the Goose compiler, no handwritten C.
# -Os with loop/SLP vectorization keeps hot cell/scroll loops fast while
# keeping the executable below 400 KiB. Unwind tables are omitted (no C++
# exceptions/backtraces are used) and exported symbols keep Wayland callback
# pointers visible to libwayland.
link=0
for a in "$@"; do
  case "$a" in
    *.o|*.a) link=1 ;;
  esac
done
OPT="-Os -ftree-loop-vectorize -ftree-slp-vectorize -fno-stack-protector -march=native -fno-plt -fno-asynchronous-unwind-tables -fno-unwind-tables -ffunction-sections -fdata-sections"
if [ "$link" = 1 ]; then
  exec cc "$@" $OPT -Wl,--gc-sections -Wl,--export-dynamic -Wl,--build-id=none -Wl,-O1 -s
else
  exec cc "$@" $OPT
fi
