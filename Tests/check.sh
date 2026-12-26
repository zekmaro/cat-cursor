#!/bin/zsh
# Checks the cat's behaviour in a pretend desktop.
set -e
cd "${0:A:h}/.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp Tests/check.swift "$T/main.swift"
swiftc -O -o "$T/check" Sources/DeskCat/Brain.swift Sources/DeskCat/Senses.swift Sources/DeskCat/Bird.swift "$T/main.swift"
"$T/check"
