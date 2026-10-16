#!/usr/bin/env bash
# Builds the Go server from a clean state: compiles ../model into build/lib (the shared library)
# and build/binding (its Go binding) with `souther compile --target native`, then builds the
# server into build/todomvc. The model's example rows run as part of the compile.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"

# On macOS, a Command Line Tools linker older than the newest SDK it ships cannot read that SDK's
# .tbd files ("unknown architecture arm64e.x1-macos"). When the default SDK does not link, fall
# back to the newest one that does. SDKROOT, when set, is used as it is.
if [[ "$(uname)" == Darwin && -z "${SDKROOT:-}" ]]; then
    probe="$(mktemp -d)"
    trap 'rm -rf "$probe"' EXIT
    echo 'int f(void){return 0;}' > "$probe/t.c"
    if ! cc -shared -o "$probe/t.dylib" "$probe/t.c" 2>/dev/null; then
        sdks="$(dirname "$(xcrun --show-sdk-path)")"
        for sdk in $(ls -d "$sdks"/MacOSX[0-9]*.*.sdk 2>/dev/null | sort -rV); do
            if SDKROOT="$sdk" cc -shared -o "$probe/t.dylib" "$probe/t.c" 2>/dev/null; then
                export SDKROOT="$sdk"
                echo "using SDKROOT=$SDKROOT" >&2
                break
            fi
        done
    fi
fi

rm -rf build
"${SOUTHER:-souther}" compile --target native --library build/lib \
    --binding go build/binding \
    --binding-option package=github.com/kawasima/souther-todomvc/go/internal/todomvc \
    ../model

go mod tidy
go vet ./...
go build -o build/todomvc .
echo "built build/todomvc"
