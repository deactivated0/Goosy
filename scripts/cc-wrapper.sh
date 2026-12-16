#!/bin/sh
# Goosy build wrapper: pure C from the Goose compiler, no handwritten C.
# Size-optimized Clang build: -Oz keeps the binary small while the parser's
# fast paths still exceed the throughput target. Unwind tables are omitted
# (no C++ exceptions/backtraces are used), dead sections are collected, and a
# dynamic list exports only the Wayland callback symbols resolved at runtime.
# --as-needed must come before the libraries so unused -lm is not loaded.
link=0
for a in "$@"; do
  case "$a" in
    *.o|*.a) link=1 ;;
  esac
done
OPT="-Oz -march=native -fno-stack-protector -fno-plt -fno-asynchronous-unwind-tables -fno-unwind-tables -ffunction-sections -fdata-sections -fno-ident -fmerge-all-constants"
if [ "$link" = 1 ]; then
  exec clang -Wl,--as-needed "$@" $OPT -Wl,--gc-sections -Wl,--dynamic-list=scripts/goosy.dynlist -Wl,--build-id=none -Wl,-O1 -s -Wl,--hash-style=gnu
else
  exec clang "$@" $OPT
fi
