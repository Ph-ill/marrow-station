"""Reject missing or sustained single-digit WALK update rates after warmup."""
import re
import sys
from pathlib import Path

samples = re.findall(r"frame pacing post-warmup: ([0-9.]+) fps \([0-9]+ updates in ([0-9.]+)s\)",
                     Path(sys.argv[1]).read_text())
if not samples:
    sys.exit("missing post-warmup WALK pacing sample")
for fps, seconds in samples:
    if float(seconds) < 5 or float(fps) < 10:
        sys.exit(f"WALK pacing regression: {fps} fps over {seconds}s")
print(f"WALK pacing OK: {samples}")
