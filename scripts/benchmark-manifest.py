"""Hash each build input or output once, in bytewise path order."""

import argparse
import hashlib
import os
import stat
import sys
from pathlib import Path


def entries():
    # find -print0 preserves names with spaces. Tabs and line breaks
    # cannot be represented in the existing tab-separated reports.
    names = set(sys.stdin.buffer.read().split(b"\0"))
    names.discard(b"")
    for raw in sorted(names):
        if b"\t" in raw or b"\n" in raw:
            raise ValueError(f"unrepresentable file name: {raw!r}")
        name = os.fsdecode(raw)
        yield name, os.lstat(name)


def digest(name):
    with open(name, "rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def record_inputs():
    # Input symlinks are part of the checkout. Hash the bytes that the
    # compiler reads through each link, preserving the link's own mode.
    print("sha256\tbytes\tmode_octal\tpath")
    for name, info in entries():
        mode = stat.S_IMODE(info.st_mode)
        print(digest(name), os.path.getsize(name), f"{mode:o}", name, sep="\t")


def record_outputs(directory):
    # Output symlinks may point outside the build tree. Record their
    # destinations without following them or hashing their targets.
    with (
        (directory / "target-manifest.tsv").open("w") as manifest,
        (directory / "target-sha256.txt").open("w") as hashes,
    ):
        print("type\tmode_octal\tbytes\tsha256\tlink_target\tpath", file=manifest)
        for name, info in entries():
            mode = stat.S_IMODE(info.st_mode)
            kind, checksum, link = "other", "", ""
            if stat.S_ISREG(info.st_mode):
                kind = "file"
                checksum = digest(name)
                print(f"{checksum}  {name}", file=hashes)
            elif stat.S_ISDIR(info.st_mode):
                kind = "directory"
            elif stat.S_ISLNK(info.st_mode):
                kind = "symlink"
                link = os.readlink(name)
                if "\t" in link or "\n" in link:
                    raise ValueError(f"unrepresentable link target: {link!r}")
            print(
                kind,
                f"{mode:o}",
                info.st_size,
                checksum,
                link,
                name,
                sep="\t",
                file=manifest,
            )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--outputs", type=Path, help="write target reports here")
    options = parser.parse_args()
    if options.outputs:
        record_outputs(options.outputs)
    else:
        record_inputs()
