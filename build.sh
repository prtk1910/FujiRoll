set -e
cd "$(dirname "$0")"
cmake -S libfuji -B libfuji/build
cmake --build libfuji/build -j4
cc -Ilibfuji/src -Ilibfuji/libpict/src pull.c libfuji/src/jank.c libfuji/build/libfuji.a libfuji/build/libpict/libpict.a $(pkg-config --cflags --libs libusb-1.0) -o pull
