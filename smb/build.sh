#!/bin/zsh
# Baut pcsmb zweimal: für den Mac (Test im Emulator) und statisch für den Kindle (ARM, musl).
# Braucht cmake und zig; libsmb2 (LGPL-2.1) wird bei Bedarf nach vendor/libsmb2 geholt.
set -e
basis=${0:A:h:h}
src=$basis/vendor/libsmb2
[[ -d $src ]] || git clone -q --depth 1 --branch libsmb2-7.0.0 https://github.com/sahlberg/libsmb2 $src
opts=(-DBUILD_SHARED_LIBS=OFF -DENABLE_EXAMPLES=OFF -DENABLE_UTILS=OFF -DENABLE_LIBKRB5=OFF -DENABLE_GSSAPI=OFF
      -DENABLE_LIBDCERPC=OFF -DENABLE_LIBQUIC=OFF -DENABLE_RDMA=OFF -DCMAKE_BUILD_TYPE=MinSizeRel)
bauen() { # name, cc, extra-flags...
  local b=$basis/smb/build-$1 cc=$2; shift 2
  local cross=()
  [[ $1 == kindle ]] || [[ $b == *kindle ]] && cross=(-DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=arm -DCMAKE_AR=$basis/smb/zigcc/ar -DCMAKE_RANLIB=$basis/smb/zigcc/ranlib)
  cmake -S $src -B $b $opts $cross -DCMAKE_C_COMPILER="$cc" -DCMAKE_C_FLAGS="$*" >/dev/null
  cmake --build $b -j8 --target smb2 >/dev/null
  "$cc" "$@" -Os -I$src/include -I$src/include/smb2 -o $b/pcsmb $basis/smb/pcsmb.c "$(find $b -name 'libsmb2.a')"
  echo "$b/pcsmb"
}
bauen mac clang
mkdir -p $basis/smb/zigcc && printf '#!/bin/sh\nexec zig cc -target arm-linux-musleabihf "$@"\n' > $basis/smb/zigcc/cc && chmod +x $basis/smb/zigcc/cc
bauen kindle $basis/smb/zigcc/cc -static -mcpu=cortex_a7
cp $basis/smb/build-kindle/pcsmb $basis/app/bin/pcsmb 2>/dev/null || { mkdir -p $basis/app/bin; cp $basis/smb/build-kindle/pcsmb $basis/app/bin/pcsmb; }
file $basis/app/bin/pcsmb
