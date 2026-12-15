#!/usr/bin/env python3
"""Sets the SDK version recorded in every Mach-O binary of an IPA (LC_BUILD_VERSION).

Pourquoi : le build xtool sous Linux inscrit « SDK 18.0 » dans le binaire. iOS 26 et plus
affichent alors l'app en mode compatibilité (ancien design, pas de Liquid Glass).
On corrige cette étiquette avant l'installation (Sideloadly re-signe l'app ensuite).

Usage : python3 Support/set-sdk-version.py Fonte.ipa [26.0]
"""
import os
import struct
import sys
import zipfile

LC_BUILD_VERSION = 0x32
MH_MAGIC_64 = b"\xcf\xfa\xed\xfe"


def patch(binary: bytes, sdk: int) -> bytes:
    data = bytearray(binary)
    ncmds = struct.unpack_from("<I", data, 16)[0]
    offset = 32  # mach_header_64
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", data, offset)
        if cmd == LC_BUILD_VERSION:
            struct.pack_into("<I", data, offset + 16, sdk)  # platform, minos, sdk
        offset += size
    return bytes(data)


def main() -> None:
    path = sys.argv[1]
    major, minor = (sys.argv[2] if len(sys.argv) > 2 else "26.0").split(".")
    sdk = (int(major) << 16) | (int(minor) << 8)
    temp = path + ".tmp"
    with zipfile.ZipFile(path) as source, zipfile.ZipFile(temp, "w", zipfile.ZIP_DEFLATED) as target:
        for info in source.infolist():
            data = source.read(info)
            if data[:4] == MH_MAGIC_64:
                data = patch(data, sdk)
                print(f"{info.filename} : SDK {major}.{minor}")
            target.writestr(info, data)
    os.replace(temp, path)


if __name__ == "__main__":
    main()
