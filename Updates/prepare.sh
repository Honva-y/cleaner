#!/bin/bash
set -euo pipefail
version=2.11.1
sha=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
dir=.build/sparkle
mkdir -p "$dir"
cd "$dir"
if [[ ! -f dist.tar.xz ]] || ! echo "$sha  dist.tar.xz" | shasum -a 256 -c - >/dev/null; then
    curl -fsSL --retry 3 "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o dist.tar.xz
    echo "$sha  dist.tar.xz" | shasum -a 256 -c -
fi
if [[ ! -f "$sha.ready" || ! -x bin/sign_update || ! -f Sparkle.framework/Sparkle ]]; then
    rm -rf Sparkle.framework bin
    tar xf dist.tar.xz ./Sparkle.framework ./bin ./LICENSE
    codesign --verify --deep --strict Sparkle.framework
    touch "$sha.ready"
fi
