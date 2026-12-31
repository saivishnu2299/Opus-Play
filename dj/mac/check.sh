#!/bin/sh
# Checks the decks' C without a sound: the callback can't block (the compiler proves it), what it makes is measured, the
# threads don't race (ThreadSanitizer), and no byte is misused. All of it at once: about 40 seconds.
cd "$(dirname "$0")" || exit 1
out="${TMPDIR:-/tmp}/dj-check"
mkdir -p "$out"
flags="-std=gnu17 -g -Wall -Wextra"
libs="-framework AudioToolbox -framework CoreAudio -framework CoreFoundation"
clang $flags -DREAL -Wfunction-effects -Werror=function-effects -fsyntax-only check.c || exit 1
clang $flags -O2 check.c $libs -o "$out/plain" && "$out/plain" & a=$!
clang $flags -O2 -fsanitize=thread check.c $libs -o "$out/thread" && "$out/thread" & b=$!
clang $flags -O2 -fsanitize=address,undefined check.c $libs -o "$out/address" && "$out/address" & c=$!
bad=0
wait $a || bad=1; wait $b || bad=1; wait $c || bad=1
exit $bad
