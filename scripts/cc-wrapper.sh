#!/bin/sh
# Goosy build wrapper: export C callback symbols for Wayland listeners and
# enable CPU-specific optimization. No handwritten C sources are compiled.
link=0
for a in "$@"; do
  case "$a" in
    *.o|*.a) link=1 ;;
  esac
done
if [ "$link" = 1 ]; then
  exec cc -O3 -march=native -fno-plt -Wl,--export-dynamic -Wl,-O1 "$@"
else
  exec cc -O3 -march=native -fno-plt "$@"
fi
