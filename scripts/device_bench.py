#!/usr/bin/env python3
"""Token-bound iPhone benchmark collection; invoked by device-bench.sh."""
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
import uuid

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
if not re.fullmatch(r"[0-9a-f]{40}", sha):
    sys.exit("IPA must contain the full branch-head build SHA")
token = uuid.uuid4().hex
out = Path("bench-out") / sha / token
out.mkdir(parents=True, exist_ok=True)
timeout = int(os.environ.get("MARROW_BENCH_TIMEOUT", "180"))
log_process = None
launched = threading.Event()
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
                if launched.is_set() and "AUTOBENCH " in line and f"run={token}" in line and f"build={sha}" in line:
                    print(line.rstrip(), flush=True)
                    if "AUTOBENCH DONE " in line:
                        done.set()  # Secondary signal: still require the matching AFC artifact.
    reader = threading.Thread(target=stream, daemon=True)
    reader.start()
    time.sleep(1)  # Subscribe before launch so even a fast failure is captured.
    # Both mechanisms reach SpikeLaunch; explicit kill avoids reusing an old process.
    launched.set()
    run(["developer", "dvt", "launch", "--tunnel", "", "--kill-existing",
         "--env", "MARROW_AUTOBENCH=1", "--env", f"MARROW_AUTOBENCH_RUN={token}",
         f"{bundle} autoBench autoBenchRun={token}"], "launch.log", 45)
    deadline = time.monotonic() + timeout
    candidate = out / "candidate.json"
    while time.monotonic() < deadline:
        try:
            candidate.unlink(missing_ok=True)
            # apps pull uses house_arrest + AFC. Missing/stale files during the run are expected.
            run(["apps", "pull", "--udid", udids[0], "--documents", bundle,
                 "/autobench-latest.json", str(candidate)], "pull.log",
                max(1, min(15, deadline - time.monotonic())))
            report = json.loads(candidate.read_text())
            if isinstance(report, dict) and report.get("run_token") == token and report.get("build_git_sha") == sha:
                candidate.replace(out / "autobench-latest.json")
                break
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
        # Syslog can be silent or exit on sideloaded iOS apps; AFC remains authoritative.
        done.wait(min(2, max(0, deadline - time.monotonic())))
        done.clear()
    else:
        raise TimeoutError(f"No matching AFC report for run={token} build={sha}; see launch.log/pull.log")
    subprocess.run([sys.executable, str(script_dir / "check_autobench.py"),
                    str(out / "autobench-latest.json"), token, sha], check=True)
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
