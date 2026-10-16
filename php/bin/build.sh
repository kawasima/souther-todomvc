#!/usr/bin/env bash
# Builds ../model into build/lib (the shared library) and build/binding (its PHP binding, namespace
# Todo) with the released native backend, then installs the Composer dependencies. The model's
# example rows run as part of the compile, so a row that does not hold refuses the build.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"

# On macOS, a Command Line Tools SDK newer than its own linker makes every link fail with
# "tapi error: malformed file ... unknown architecture". If the default SDK cannot link a trivial
# library, fall back to the newest installed SDK that can. SDKROOT set by the caller always wins.
if [[ "$(uname)" == Darwin && -z "${SDKROOT:-}" ]]; then
    probe="$(mktemp -d)"
    trap 'rm -rf "$probe"' EXIT
    echo 'int f(void){return 0;}' > "$probe/t.c"
    if ! clang -shared -o "$probe/t.dylib" "$probe/t.c" 2>/dev/null; then
        for sdk in $(ls -d "$(xcode-select -p)"/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -rV); do
            if SDKROOT="$sdk" clang -shared -o "$probe/t.dylib" "$probe/t.c" 2>/dev/null; then
                export SDKROOT="$sdk"
                echo "default SDK cannot link; using SDKROOT=$sdk"
                break
            fi
        done
    fi
fi

rm -rf build
souther compile --target native --library build/lib \
    --binding php build/binding --binding-option namespace=Todo ../model
composer install --no-interaction --quiet
