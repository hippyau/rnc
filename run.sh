#!/usr/bin/env bash
# Launch the Linux release. Use ./run.sh --build after editing the app.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

case "$(uname -m)" in
  x86_64) arch=x64 ;;
  aarch64) arch=arm64 ;;
  *) echo "Unsupported Linux architecture: $(uname -m)" >&2; exit 1 ;;
esac

app="$PWD/build/linux/$arch/release/bundle/rnc"
if [[ ${1:-} == --build || ! -x $app ]]; then
  if [[ ${1:-} == --build ]]; then shift; fi
  if [[ -x .flutter-sdk/bin/flutter ]]; then
    export PATH="$PWD/.flutter-sdk/bin:$PATH"
  fi
  flutter build linux --release
fi

exec "$app" "$@"
