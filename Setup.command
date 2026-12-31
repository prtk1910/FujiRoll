#!/bin/zsh
set -e
cd "${0:A:h}"
for tool in cc cmake pkg-config python3 git; do
 command -v "$tool" >/dev/null || { echo "Missing $tool. See README.md"; exit 1; }
done
pkg-config --exists libusb-1.0 || { echo "Install libusb first"; exit 1; }
if [[ ! -d libfuji ]]; then
 git clone https://github.com/petabyt/libfuji.git libfuji
fi
git -C libfuji checkout --detach c0c4888ac4b970b348f7361f9f61c2605e205ae6
git -C libfuji -c url.https://github.com/.insteadOf=git@github.com: submodule update --init --recursive
sh build.sh
echo "Ready. Open Import.command."
