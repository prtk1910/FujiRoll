# Fuji Roll for iPhone · 1.2

Browse previews and import selected JPEGs and movies (MOV) directly from a Fujifilm camera over Wi-Fi. Once installed, the app works without the Mac importer or an internet connection. JPEG import was tested on the X-T10, and movie import on the X-T20. Similar cameras that use the same Wireless Communication mode may work. RAW is not supported.

## Build on a Mac

Use a Mac with full Xcode installed, the iPhoneOS SDK, Git and an iPhone running iOS 17 or later. Open Xcode once to finish setup. The first build needs internet access for dependencies. No Xcode project or Homebrew libraries are required.

From a fresh Terminal window, run

```sh
git clone https://github.com/prtk1910/FujiRoll.git
cd FujiRoll
./ios/build.sh
open -R ios/build/FujiRoll.ipa
```

If you already cloned the repository, run the last two commands from its root. If Xcode is installed somewhere other than /Applications/Xcode.app, set DEVELOPER_DIR to its Contents/Developer directory first.

The script compiles an arm64 device build and checks the archive. Its ad hoc signature is for packaging only. The next step signs it for your phone.

## Install or update with iloader

1. Download [iloader](https://iloader.app/) from its official site. Connect the unlocked iPhone by USB and trust the Mac if prompted.
2. Sign in inside iloader, select the connected iPhone, choose **Import IPA**, then select **ios/build/FujiRoll.ipa**. Wait for signing and installation to finish.
3. If prompted on the phone, trust the signing account under **Settings → General → VPN & Device Management**. If required, enable **Settings → Privacy & Security → Developer Mode**, restart and confirm.
4. Open Fuji Roll. For updates or signing refreshes, repeat the import using the same signing account and app identifier. Back up photos before reinstalling. Deleting the app can remove its local files.

Apple's [free provisioning profiles](https://developer.apple.com/support/compare-memberships/) expire after seven days. Re-sign before expiry if you need the app while travelling.

## Transfer photos and movies

1. Start **Wireless Communication** on the camera. Join the camera's Wi-Fi in iPhone Settings and stay connected even without internet access.
2. Tap **Browse camera**. Allow Local Network access and approve FujiRoll on the camera. Keep the app in the foreground.
3. Select thumbnails as they appear. **Import** ends browsing after the current preview and downloads only the selection. While scanning, **Select shown** includes only images already discovered for the selected date. Wait for scanning to finish to select an entire day. Use the type filter to leave movies out. **Stop** cancels the current file and keeps the ones already saved.
4. Originals stay in **Files → On My iPhone → Fuji Roll**. In **Saved**, open one image to share it or copy it to Photos. Use **Save All to Photos** for the whole collection or choose a date or type for **Save Shown to Photos**. Grant add-only Photos permission when prompted.

Movies transfer slowly over the camera's Wi-Fi, so use a card reader for long clips. Movies over 4 GB are refused because the protocol cannot report their size.

Duplicate checks use camera timestamps and filenames. Version 1.2 tracks successful Photos exports locally. It cannot detect copies made before 1.2 or outside the app, or notice deletions from Photos. Keep your card originals until you verify the files.

If connection fails, disconnect other camera clients, restart Wireless Communication, rejoin the camera network and check Local Network permission for Fuji Roll in Settings.

## Source and dependencies

App.swift contains the interface, transfer queue and Photos exporter. bridge.h and camera.c connect Swift to the camera libraries. The build pins [libfuji](https://github.com/petabyt/libfuji/tree/c0c4888ac4b970b348f7361f9f61c2605e205ae6) and its libpict submodule. See [MIT](FujiLicense.txt) and [Apache 2.0](PictLicense.txt) notices. Both notices are included in the built app.

Keep signing identities, pairing records, imported photos and build outputs local. The iOS folder has a source-only Git allowlist.
