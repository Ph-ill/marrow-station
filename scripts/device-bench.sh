#!/usr/bin/env bash
# Linux USB runner. CLI verified with pymobiledevice3 11.71.0 --help.
set -euo pipefail
if [[ $# != 1 || ! -f "$1" ]]; then
  echo "Usage: scripts/device-bench.sh /path/to/signed.ipa" >&2
  exit 2
fi
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec python3 - "$1" "$script_dir" <<'PY'
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import threading
import time
import zipfile

ipa = Path(sys.argv[1]).resolve()
script_dir = Path(sys.argv[2])
tool = shutil.which("pymobiledevice3")
if not tool:
    sys.exit("pymobiledevice3 is required (tested with 11.71.0)")
with zipfile.ZipFile(ipa) as archive:
    info_path = next(n for n in archive.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info.plist", n))
    info = plistlib.loads(archive.read(info_path))
    bundle = info["CFBundleIdentifier"]
    sha_path = info_path.removesuffix("Info.plist") + "build-git-sha.txt"
    sha = archive.read(sha_path).decode().strip() if sha_path in archive.namelist() else str(info["CFBundleVersion"])
if not re.fullmatch(r"[A-Za-z0-9._-]+", sha):
    sys.exit("Invalid build SHA/version in IPA")
out = Path("bench-out") / sha
out.mkdir(parents=True, exist_ok=True)
timeout = int(os.environ.get("MARROW_BENCH_TIMEOUT", "180"))
log_process = None
done = threading.Event()

def run(args, name, limit=120):
    with (out / name).open("w") as log:
        subprocess.run([tool, *args], stdin=subprocess.DEVNULL, stdout=log,
                       stderr=subprocess.STDOUT, check=True, timeout=limit,
                       env={**os.environ, "PYTHONUNBUFFERED": "1", "NO_COLOR": "1"})

try:
    # Exactly one USB phone and one tunneld target: empty --tunnel then never prompts.
    devices = subprocess.check_output([tool, "usbmux", "list", "--usb", "--simple"],
                                      stdin=subprocess.DEVNULL, timeout=15, text=True)
    udids = json.loads(devices)
    if not isinstance(udids, list) or not all(isinstance(item, str) for item in udids):
        raise RuntimeError("Unexpected usbmux list output")
    if len(udids) != 1:
        raise RuntimeError("Connect exactly one USB iPhone; found: " + repr(udids))
    run(["apps", "install", "--udid", udids[0], str(ipa)], "install.log")
    log_process = subprocess.Popen([tool, "syslog", "live", "--udid", udids[0]],
                                  stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, text=True, bufsize=1,
                                  env={**os.environ, "PYTHONUNBUFFERED": "1", "NO_COLOR": "1"})
    def stream():
        with (out / "syslog.log").open("w") as log:
            for line in log_process.stdout:
                log.write(line)
                log.flush()
                if "AUTOBENCH " in line:
                    print(line.rstrip(), flush=True)
                if "AUTOBENCH DONE " in line:
                    done.set()
    reader = threading.Thread(target=stream, daemon=True)
    reader.start()
    time.sleep(1)  # Subscribe before launch so even a fast failure is captured.
    if log_process.poll() is not None:
        raise RuntimeError("syslog exited before launch; see syslog.log")
    run(["developer", "dvt", "launch", "--tunnel", "", bundle + " autoBench"], "launch.log", 45)
    deadline = time.monotonic() + timeout
    while not done.wait(0.5):
        if log_process.poll() is not None:
            raise RuntimeError("syslog exited before AUTOBENCH DONE")
        if time.monotonic() >= deadline:
            raise TimeoutError("No AUTOBENCH DONE within timeout")
    run(["apps", "pull", "--udid", udids[0], "--documents", bundle,
         "/autobench-latest.json", str(out / "autobench-latest.json")], "pull.log", 45)
    subprocess.run([sys.executable, str(script_dir / "check_autobench.py"),
                    str(out / "autobench-latest.json")], check=True)
    run(["developer", "dvt", "screenshot", "--tunnel", "", str(out / "shader.png")], "screenshot.log", 45)
    print("Benchmark outputs:", out.resolve())
except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
    sys.exit(f"Device benchmark failed: {error}. Logs: {out.resolve()}")
finally:
    if log_process is not None:
        log_process.terminate()
        try:
            log_process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            log_process.kill()
            log_process.wait()
        reader.join(timeout=5)
PY
