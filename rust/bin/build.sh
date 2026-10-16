#!/usr/bin/env bash
# Builds from a clean state: the model into build/native (the shared library) and build/rust (its
# Rust binding, the crate `model`), then the server. The model's example rows run during the compile,
# so a rule that does not hold stops the build before Cargo runs.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
rm -rf "$here/build" "$here/target"

# On macOS, a Command Line Tools SDK newer than its own ld cannot be linked against ("tapi error:
# malformed file ... unknown architecture"). Unless SDKROOT is set, try a trivial link and fall back
# to the newest SDK that links. Both the native backend and cargo link through it.
if [[ "$(uname)" == Darwin && -z "${SDKROOT:-}" ]]; then
    probe="$(mktemp -d)"
    links() { echo 'int main(void){return 0;}' | SDKROOT="$1" cc -x c - -o "$probe/a.out" 2>/dev/null; }
    if ! links "$(xcrun --show-sdk-path)"; then
        for sdk in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk | sort -V -r); do
            if links "$sdk"; then export SDKROOT="$sdk"; echo "linking against $sdk"; break; fi
        done
    fi
    rm -rf "$probe"
fi

"${SOUTHER:-souther}" compile --target native --library "$here/build/native" \
    --binding rust "$here/build/rust" --binding-option crate=model "$here/../model"

cargo build --release --manifest-path "$here/Cargo.toml"
