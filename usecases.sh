#!/bin/zsh
# Situations from daily use, without permission, real clipboard or screen. ./usecases.sh [seconds for the long run, normally 15]
cd "${0:A:h}"; mkdir -p build
swiftc -Onone -swift-version 5 -target $(uname -m)-apple-macos15.4 $(ls Sources/*.swift | grep -v main.swift) LiveTest/usecases/main.swift -o build/usecases 2>build/usecases.err || { grep error: build/usecases.err; exit 1; }
P=(); for i in 1 2 3 4; do build/usecases ${1:-15} part$i >build/uses-$i.txt 2>/dev/null & P+=($!); done
K=0; for i in 1 2 3 4; do wait $P[$i] || K=1; cat build/uses-$i.txt; done; exit $K
