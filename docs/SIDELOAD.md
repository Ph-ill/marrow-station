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
`build N`, so you can tell which build you have installed.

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

## Troubleshooting

- **"Untrusted Developer" on launch:** open **Settings → General → VPN & Device Management**, select your Apple ID
  and trust it.
- **The app won't open after about a week:** the signature expired. Refresh it in SideStore or AltStore.
- **A black screen with monospaced error text:** the bundled `Content/*.json` failed validation. The text names the
  file and JSON path. CI checks this too, so it would point to a broken build. Please report it.
