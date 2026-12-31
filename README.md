# Fuji Roll for macOS

Browse Fujifilm camera thumbnails over Wi-Fi, select JPEGs by capture date or individually, and import them to a Mac folder. No cloud account required.

**Experimental compatibility** — JPEG transfer tested on one X-T10. Thumbnail browsing has also been tested on the X-T10. Other cameras offering the same legacy Fujifilm Wireless Communication protocol may work. Bluetooth pairing, XApp-only cameras and video are outside this version. No camera serial number or personal Wi-Fi credentials are required.

## Install on macOS

Install Xcode Command Line Tools and Homebrew first. While online, run

```sh
brew install cmake pkgconf libusb python
git clone https://github.com/prtk1910/FujiRoll.git
cd FujiRoll
./Setup.command
python3 test_picker.py
```

Setup builds a pinned revision of [libfuji](https://github.com/petabyt/libfuji) (MIT) and its libpict submodule (Apache 2.0). Their licenses are in their respective checkouts. This independent project is unaffiliated with Fujifilm.

## Import and share

Use only trusted camera networks and a dedicated destination folder. The gallery serves matching JPEG filenames in that folder. Keep your card originals until you have checked your imports. Duplicate detection uses capture time and filename, so use separate folders for different cameras.

Double-click Import.command. Start Wireless Communication on the X-T10, join its Wi-Fi on the Mac, click Browse camera and approve FujiRoll. Allow local network access if prompted. Browsing requests metadata and previews only. After scanning, choose a date and Select day or tap thumbnails. Selections accumulate across dates. Clear resets all selections. Import selected saves only checked photos. Stop finishes the current file. Restart browsing for another batch. Saved files are skipped. Keep that folder for deduplication. Check transfer.log for errors. Camera settings may resize photos.

After import, stop the server with Control-C in its Terminal. Rejoin trusted home Wi-Fi on both devices. Double-click Share.command and open the printed iPhone address in Safari. If .local fails, replace the hostname with the Mac's Wi-Fi IP, keeping the port and private path. Tap an image and long-press to save. Sharing uses unencrypted HTTP and anyone with the URL on the network can view photos and start imports. Stop with Control-C when done.

Requires Python 3. Rebuild the Mac helper with sh build.sh using CMake, pkg-config, libusb and the included libfuji checkout. The 30-minute transfer timeout allows retrying a large card in batches. Original bulk import verified on X-T10. Thumbnail browsing verified on X-T10.

Mac startup: double-click Import.command. Before browsing, click Choose folder to change the destination. The choice persists in destination.json. Existing files stay in their original folder. Gallery and duplicate checks follow the current destination. Select Photos inside FujiTransfer to return to the default. Stop the server with Control-C before switching to Share.command.

## Formats

JPEG is the default. RAW lists separate .RAF objects advertised by the camera. JPEG + RAW requires both formats with matching capture timestamp and filename stem. Changing formats clears selections. Saved files are skipped individually. RAW support is experimental and has only been tested with simulated selections. Some cameras only expose JPEGs over wireless communication even when shooting RAW + JPEG. Use a card reader if the RAF originals are unavailable. Run node test_formats.js to check selection logic.
