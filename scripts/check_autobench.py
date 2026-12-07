#!/usr/bin/env python3
"""Validate the benchmark artifact's schema, never gate simulator performance."""
import json
import math
import sys

with open(sys.argv[1]) as source:
    report = json.load(source)
for key in ("run_token", "device_model", "ios_version", "build_git_sha", "reason"):
    assert isinstance(report[key], str) and report[key], key
if len(sys.argv) > 2:
    assert report["run_token"] == sys.argv[2], "run token mismatch"
    assert report["build_git_sha"] == sys.argv[3], "build identity mismatch"
assert report["verdict"] in ("PASS", "FAIL", "INCONCLUSIVE")
assert set(report["modes"]) == {"OFF", "SHADER", "FALLBACK"}
for mode in report["modes"].values():
    for key in ("displayed_fps_avg", "fps_min", "cpu_ms_avg", "field_ms", "fill_ms"):
        assert isinstance(mode[key], (int, float)) and math.isfinite(mode[key]), key
    for key in ("failed_buffers", "samples"):
        assert isinstance(mode[key], int) and mode[key] >= 0, key
    for key in ("frame_gpu_ms_avg", "frame_gpu_ms_p95"):
        assert key in mode
        assert mode[key] is None or (math.isfinite(mode[key]) and mode[key] > 0), key
for key in ("shader_delta_ms", "fallback_delta_ms"):
    assert key in report
    assert report[key] is None or math.isfinite(report[key]), key
print("AUTOBENCH JSON valid:", sys.argv[1])
