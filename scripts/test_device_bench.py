#!/usr/bin/env python3
"""Exercise the real collector with a fake USB phone, including silent syslog and stale AFC data."""
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
import zipfile

SCRIPT = Path(__file__).resolve().parent / "device-bench.sh"
SHA = "9abdcfd" + "0" * 33
FAKE = r'''#!/usr/bin/env python3
import json, os, pathlib, sys, time
args = sys.argv[1:]
root = pathlib.Path(os.environ["PHONE_STATE"])
if args[:2] == ["usbmux", "list"]: print('["phone"]')
elif args[:2] == ["syslog", "live"]:
    print("AUTOBENCH DONE stale run=old build=wrong", flush=True)
    time.sleep(60)
elif args[:3] == ["developer", "dvt", "launch"]:
    assert "--kill-existing" in args
    command = args[-1].split()
    assert command[1] == "autoBench"
    token = command[2].split("=", 1)[1]
    assert f"MARROW_AUTOBENCH_RUN={token}" in args
    (root / "token").write_text(token)
elif args[:2] == ["apps", "pull"]:
    n = int((root / "pulls").read_text()) if (root / "pulls").exists() else 0
    (root / "pulls").write_text(str(n+1))
    token = (root / "token").read_text()
    # First return an old result; second the correct token with the wrong build.
    mode = dict(displayed_fps_avg=60, fps_min=60, frame_gpu_ms_avg=3,
                frame_gpu_ms_p95=4, cpu_ms_avg=1, field_ms=1, fill_ms=1,
                failed_buffers=0, samples=600, fresh=True)
    report = dict(run_token=token if n else "old", build_git_sha=os.environ["TEST_SHA"] if n != 1 else "wrong",
                  device_model="iPhone", ios_version="27.2.1", reason="test", verdict="PASS",
                  modes={m: mode for m in ["OFF", "SHADER", "FALLBACK"]},
                  shader_delta_ms=0.5, fallback_delta_ms=0.5)
    if os.environ.get("STALE_ONLY"): report["run_token"] = "old"
    pathlib.Path(args[-1]).write_text(json.dumps(report))
'''

class DeviceBenchTests(unittest.TestCase):
    def exercise(self, stale=False):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake = root / "pymobiledevice3"
            fake.write_text(FAKE)
            fake.chmod(0o755)
            ipa = root / "app.ipa"
            with zipfile.ZipFile(ipa, "w") as archive:
                archive.writestr("Payload/App.app/Info.plist", plistlib.dumps({"CFBundleIdentifier": "io.test", "CFBundleVersion": "1"}))
                archive.writestr("Payload/App.app/build-git-sha.txt", SHA)
            env = {**os.environ, "PATH": str(root) + os.pathsep + os.environ["PATH"],
                   "PHONE_STATE": str(root), "TEST_SHA": SHA, "MARROW_BENCH_TIMEOUT": "3" if stale else "20"}
            if stale: env["STALE_ONLY"] = "1"
            result = subprocess.run([str(SCRIPT), str(ipa)], cwd=root, env=env, capture_output=True, text=True, timeout=30)
            reports = list(root.glob("bench-out/*/*/autobench-latest.json"))
            if stale:
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("No matching AFC report", result.stderr)
                self.assertEqual(reports, [])
            else:
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertEqual(len(reports), 1)
                report = json.loads(reports[0].read_text())
                self.assertEqual(report["run_token"], (root / "token").read_text())
                self.assertEqual(report["build_git_sha"], SHA)
                self.assertGreaterEqual(int((root / "pulls").read_text()), 3)

    def testSilentSyslogAndStaleReports(self): self.exercise()
    def testOldDoneAndStaleReportCannotFinish(self): self.exercise(stale=True)

if __name__ == "__main__": unittest.main()
