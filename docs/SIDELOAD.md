# Sideloading the unsigned IPA

CI builds `MarrowStation-unsigned.ipa` on every push. It has no signature. SideStore or AltStore signs it with your
free Apple ID when it installs it.

## 1. Download the IPA

1. Open the repo on GitHub and go to **Actions** → **CI**. Pick a run with a green check: the latest run on `main`,
   or on the pull request branch you want to try. You can also open it from a pull request's **Checks** tab.
2. Scroll to **Artifacts** at the bottom of the run summary and download **`MarrowStation-unsigned.ipa`**.
   You need to be signed in to GitHub, because the repo is private.
   - The artifact is uploaded unzipped, so you get the `.ipa` itself and don't need to unzip anything.
   - Artifacts are deleted after **30 days**. Re-run the workflow if you need an older build again.
3. Get the file onto the iPhone: AirDrop isn't available from Linux, so use iCloud Drive in a browser, a cloud drive,
   or open the GitHub run page in Safari on the phone and download it there.

The run summary shows the build number, which matches `CFBundleVersion`. The in-game debug strip prints it as
`build N`, so you can tell which build you have installed. The same run uploads `vision-spike-smoke.png`
(artifact **vision-spike-smoke**) from the simulator. That picture is a render check. The pass/fail numbers
are the ones on the phone, described below.

## 2. Install with SideStore (recommended on Linux)

AltStore Classic needs AltServer, which runs only on macOS and Windows, to install apps and to refresh them every
7 days. SideStore needs a computer only once, for its first install and pairing file. After that it refreshes
apps on the phone itself. Follow the official guide at <https://docs.sidestore.io>, which covers Linux.

1. Install SideStore with the official guide and sign in with your Apple ID.
2. iOS 16 and later: turn on **Settings → Privacy & Security → Developer Mode** and restart the phone. The switch
   appears after the first sideloaded install attempt.
3. In SideStore, open **My Apps**, tap **+**, and choose `MarrowStation-unsigned.ipa` from Files.
4. To update, install a newer IPA the same way. It replaces the app in place and keeps its data.

**AltStore Classic** works the same way from **My Apps → +**. It refreshes only while the phone and a machine
running AltServer are on the same Wi-Fi.

## 3. Free Apple ID limits

- **7-day signature.** A free-account signature expires 7 days after install or refresh, and the app then won't
  launch. Refresh in SideStore (**My Apps → Refresh All**, or let background refresh do it) before then.
  Refreshing doesn't touch app data.
- **3 apps.** A free Apple ID can have at most 3 sideloaded apps active at once, and SideStore or AltStore itself
  counts as one. That leaves 2 slots, so Marrow Station takes one of them.
- **10 App IDs per 7 days.** Each new bundle ID you sideload registers an App ID. Marrow Station always uses the same
  one (`io.github.phill.marrowstation`; the signer may add a suffix), so updates don't use more.

## 4. Don't lose your save

There are no saves yet. Once they exist (milestone M0.3), the save lives inside the app's container. **Deleting the app, or re-signing it with a different
Apple ID, wipes the container.** Export the save first (GDD §12.6, L4.7). Refreshing or installing a newer IPA over
the existing app keeps it.

## Vision spike (M0.4)

After the app is installed, the walk scene has an **M0.4** button under the power card. Tap it. The spike is a
small arena: flesh ground to the west of a rock wall, bruise ground to the east, a lamp on each side, and a raw
marker behind the wall. **SHADER** is the real cone. **FALLBACK** lets the cone ignore the wall. **AUTO** turns
the cone; drag on the arena to aim it yourself. **WALK** goes back to the game. The mode button cycles
**SHADER → FALLBACK → OFF → SHADER**. OFF keeps all four layers, 1,000 sprites and camera/AUTO motion,
with the world effect bypassed and its single composite shader removed. Wait for a post-warmup `baseline GPU` reading in OFF before comparing modes;
keep the same resolution, motion and device conditions. A new OFF visit replaces the baseline.

The first second can show a very low fps while the shader compiles. Read the overlay once the third line stops saying `warming`:

- **PASS** — displayed fps ≥ 59 and `shader ≈` (current mode GPU minus the saved OFF GPU) ≤ 1.5 ms.
  A whole-frame GPU average ≤ 1.5 ms also suffices without a baseline. Both SHADER and FALLBACK use this gate;
  judge their visuals separately. OFF reports a baseline, never a shader pass.
- **FAIL displayed fps** — the scene is below 59 displayed fps. Turn off Low Power Mode and look again.
- **FAIL shader delta** — the measured delta is above 1.5 ms.
- **GPU inconclusive** — whole-frame GPU exceeds 1.5 ms and no OFF baseline exists in this session.
- **GPU n/a** — fresh successful GPU samples are missing. This cannot pass. Mode changes reject late callbacks;
  warmup samples are excluded and stale/failed recent measurements cannot establish a baseline.

`cpu` is how long the CPU spent encoding the frame. It is not the GDD limit. The west lamp pool should stay lit
when the cone looks away. In **SHADER**, the bruise and the raw marker east of the wall stay dark. In
**FALLBACK**, aiming the cone east shows them through the wall. The cone rim should stay soft while it turns.

The world now draws into one uncached `SKEffectNode`, then vision shades its composite once per screen pixel.
This preserves the memory fade/desaturation and unseen colour, at the cost of an offscreen world render.
Tall sprites use a cached silhouette mask carrying the topmost sprite's foot tile to the single composite,
so heads obey foot visibility across tile boundaries. It is rebuilt on layout changes, with one extra
nearest texture read per composite pixel and no extra GPU pass. Remembered composites still include
sprites rather than static-only snapshots.
Retest on the A19-class phone against the earlier OFF 3.18 ms / SHADER 6.56 ms result, then on iPhone 12
for the original gate. The timing/verdict rules are unchanged.

## Troubleshooting

- **"Untrusted Developer" on launch:** open **Settings → General → VPN & Device Management**, select your Apple ID
  and trust it.
- **The app won't open after about a week:** the signature expired. Refresh it in SideStore or AltStore.
- **A black screen with monospaced error text:** the bundled `Content/*.json` failed validation. The text names the
  file and JSON path. CI checks this too, so it would point to a broken build. Please report it.

## Unattended USB benchmark from Linux

With a trusted, unlocked iPhone in Developer Mode, a development-signed IPA, and
[pymobiledevice3](https://doronz88.github.io/pymobiledevice3/latest/guides/cli-recipes/)
installed on the ThinkPad, keep this running in another terminal:

```sh
sudo pymobiledevice3 remote tunneld
```

Connect exactly one phone over USB and ensure tunneld has exactly one target.
Then, from the repository root:

```sh
scripts/device-bench.sh /absolute/path/to/MarrowStation-signed.ipa
```

The script installs the IPA, reads its actual bundle ID (including signer changes),
starts syslog, launches `developer dvt launch --tunnel '' '<bundle-id> autoBench'`,
waits for `AUTOBENCH DONE`, pulls the shared Documents JSON with
`apps pull --documents`, validates it, and captures the final SHADER screen.
Every command has a timeout and closed stdin; no interactive selection or sudo
prompt occurs in the script. A missing tunnel, locked phone, or invalid signature
fails with logs. CLI syntax was checked against pymobiledevice3 **11.71.0**
`--help` for apps install/pull, syslog live, dvt launch/screenshot, and usbmux list.
The default completion timeout is 180 seconds; override with
`MARROW_BENCH_TIMEOUT=240 scripts/device-bench.sh /path/to/signed.ipa`.

Outputs go to `./bench-out/<embedded-git-sha>/` (bundle version if no SHA is
available): `autobench-latest.json`, `shader.png`, `syslog.log`, and command logs.
A repeated run of the same build replaces these local files.

The app accepts either launch argument `autoBench` or environment
`MARROW_AUTOBENCH=1`. It opens the spike, disables sleep during the run, and
measures OFF → SHADER → FALLBACK with AUTO motion reset to the same phase at
each measurement start. Each mode waits for the 90-frame warmup gate and fresh
GPU samples, up to five seconds, then measures for ten seconds. A capped warmup
does not manufacture valid samples. Frame GPU mean/p95 use successful frame
completions; CPU/field/fill are frame averages; displayed fps mean/min use the
existing presentation-cadence readout at quarter-second checkpoints. Any missing
or stale GPU checkpoint or failed measurement buffer prevents a pass. Deltas use
the measured OFF window, and each vision mode uses the existing ≥59 displayed
fps / ≤1.5 ms whole-frame-or-delta verdict. The final verdict requires both modes
to pass; the reason contains both individual verdicts. Unavailable GPU values
and deltas are JSON null.

Documents contains both `autobench-<ISO8601>.json` and `autobench-latest.json`,
available via USB house_arrest file sharing. Logs have stable `AUTOBENCH `
prefixes for each mode and the final summary, ending with
`AUTOBENCH DONE <timestamped-json-path>`. Afterward the screen stays in
SHADER/AUTO and the previous idle-timer setting is restored. Ordinary launches
retain their existing behavior. CI uses `MARROW_AUTOBENCH_FAST=1` (one-second
warmup cap and measurement windows), checks completion and JSON, and never gates
on simulator performance.

The USB collector passes a unique run token through both launch arguments and environment, then polls
Documents/autobench-latest.json over house_arrest/AFC. Only a report matching that token and the IPA's
full branch-head SHA completes the run. Syslog is diagnostic and may be silent on sideloaded apps;
public unified logs use subsystem `io.github.phill.marrowstation`, category `AutoBench`. Outputs are
stored under `bench-out/<branch-head-sha>/<run-token>/`. CI checks out the PR head when building IPAs.
Resizing or changing the workload invalidates measurements and the OFF baseline; unattended runs restart
at OFF. Each mode stops admission at its deadline and drains admitted buffers before changing epochs;
a five-second completion timeout makes the summary inconclusive.
