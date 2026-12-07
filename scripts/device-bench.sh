#!/usr/bin/env bash
# Linux USB runner. CLI verified with pymobiledevice3 11.71.0 --help.
set -euo pipefail
if [[ $# != 1 || ! -f "$1" ]]; then
  echo "Usage: scripts/device-bench.sh /path/to/signed.ipa" >&2
  exit 2
fi
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec python3 "$script_dir/device_bench.py" "$1" "$script_dir"
