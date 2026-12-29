"""Reconstruct the signed arm64 hex0 image and its annotated listing.

Only the instruction bytes and comments come from the assembler. The first
native tools share this header, but the original seed reserves more room
for its signature. Reproduce that layout even when the host signer changes.
"""

import re
import struct
import subprocess
import sys
from hashlib import sha256
from pathlib import Path

PAGE = 1 << 14
RESERVED = 18272
STAGE0 = Path(__file__).resolve().parents[2] / "stage0/aarch64"


def header():
    lines = (STAGE0 / "header.hex0").read_text().splitlines()
    image = bytearray.fromhex(" ".join(line.partition("#")[0] for line in lines))
    if len(image) != 0x2C8 or image[0x2A8] != 0x1D:
        raise ValueError("unexpected arm64 Mach-O template")
    # __LINKEDIT occupies two pages in memory. Its file size must agree
    # with LC_CODE_SIGNATURE before we hash the first page.
    struct.pack_into("<Q", image, 0x120, 2 * PAGE)
    struct.pack_into("<Q", image, 0x130, RESERVED)
    struct.pack_into("<I", image, 0x2B4, RESERVED)
    return image


def signature(page):
    """One SHA-256 code slot, empty requirements and no CMS signature."""
    requirements = struct.pack(">III", 0xFADE0C01, 12, 0)
    cms = struct.pack(">II", 0xFADE0B01, 8)
    name = b"hex0-aarch64-darwin\0"
    special = sha256(requirements).digest() + bytes(32)
    name_offset = 88
    hash_offset = name_offset + len(name) + len(special)
    directory = (
        struct.pack(">IIII", 0xFADE0C02, hash_offset + 32, 0x20400, 2)
        + struct.pack(">IIIII", hash_offset, name_offset, 2, 1, PAGE)
        + bytes([32, 2, 0, 14])  # digest size, SHA-256, platform, log2(page size)
        + bytes(32)  # unused fields through execSegBase
        + struct.pack(">QQ", PAGE, 1)  # executable segment size and MAIN_BINARY
        + name
        + special
        + sha256(page).digest()
    )
    # The SuperBlob index is three (type, offset) pairs after the header.
    blobs = [(0, directory), (2, requirements), (0x10000, cms)]
    offset = 12 + len(blobs) * 8
    index = b""
    for kind, blob in blobs:
        index += struct.pack(">II", kind, offset)
        offset += len(blob)
    result = (
        struct.pack(">III", 0xFADE0CC0, offset, len(blobs)) + index + directory + requirements + cms
    )
    return result.ljust(RESERVED, b"\0")


def instructions(obj):
    def dump(flag):
        return subprocess.check_output(["otool", flag, obj], text=True).splitlines()

    body = bytearray()
    for line in dump("-t"):
        if re.match(r"^[0-9a-f]{16}\s", line):
            for word in line.split()[1:]:
                body.extend(struct.pack("<I", int(word, 16)))

    listing = []
    offset = 0
    for line in dump("-tv"):
        if re.fullmatch(r"\w+:", line):
            listing.append(f"# {line}")
        elif match := re.match(r"^([0-9a-f]{16})\t(.+)", line):
            if int(match[1], 16) != offset:
                raise ValueError("non-contiguous disassembly")
            word = body[offset : offset + 4].hex(" ")
            listing.append(f"{word}  # " + match[2].replace("\t", " "))
            offset += 4
    if not body or offset != len(body):
        raise ValueError("incomplete arm64 disassembly")
    return body, listing


def rows(data, width=16):
    return [data[i : i + width].hex(" ") for i in range(0, len(data), width)]


def main(obj, output):
    image = header()
    body, listing = instructions(obj)
    padding = bytes(PAGE - len(image) - len(body))
    page = image + body + padding
    trailer = signature(page)
    (output / "seed").write_bytes(page + trailer)
    lines = [
        "# hex0-aarch64-darwin.hex0 — Darwin arm64 bootstrap seed assembler.",
        "# Assemble with hex0 and compare every byte with seed/hex0-aarch64-darwin.",
        "# See hex0-aarch64-darwin.S for the corresponding assembly.",
        "",
        "# Mach-O load commands. One 16 KiB __TEXT page precedes __LINKEDIT.",
        *rows(image),
        "",
        "# Program text at 0x2c8.",
        *listing,
        "",
        "# Zero padding to the end of the signed page.",
        *rows(padding, 32),
        "",
        "# Ad hoc signature. The three slots occupy 260 bytes of the 18,272",
        "# reserved by the original signer. The remaining bytes are zero.",
        *rows(trailer),
    ]
    (output / "seed.hex0").write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
