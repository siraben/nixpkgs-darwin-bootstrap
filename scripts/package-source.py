#!/usr/bin/env python3
"""Export a committed, symlink-preserving source release, never a dirty checkout."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import posixpath
import subprocess
import tarfile
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LFS_HEADER = b"version https://git-lfs.github.com/spec/v1\n"


def git(repo: Path, *args: str) -> bytes:
    return subprocess.check_output(["git", "-C", str(repo), *args])


def validate_archive(path: Path, prefix: str, entries: dict[str, str]) -> None:
    """Fail before publishing if Git's export loses an input or imports a pointer."""
    seen: set[str] = set()
    with tarfile.open(path, "r:gz") as archive:
        for member in archive:
            if member.isdir() and member.name == prefix.rstrip("/"):
                continue
            if not member.name.startswith(prefix) or ".." in member.name.split("/"):
                raise ValueError(f"unsafe archive path: {member.name}")
            if member.isdir():
                continue
            name = member.name[len(prefix) :]
            if name in seen or name not in entries:
                raise ValueError(f"unexpected or duplicate archive input: {name}")
            seen.add(name)
            mode = entries[name]
            if mode == "120000":
                if not member.issym() or member.linkname.startswith("/"):
                    raise ValueError(f"symlink not preserved or not relative: {name}")
                target = posixpath.normpath(
                    posixpath.join(posixpath.dirname(name), member.linkname)
                )
                if target == ".." or target.startswith("../"):
                    raise ValueError(f"symlink escapes source tree: {name}")
                if (
                    target != "."
                    and target not in entries
                    and not any(p.startswith(target + "/") for p in entries)
                ):
                    raise ValueError(f"symlink target absent from source release: {name}")
            elif mode in ("100644", "100755"):
                expected_mode = 0o755 if mode == "100755" else 0o644
                if not member.isfile() or member.mode & 0o777 != expected_mode:
                    raise ValueError(f"file type/mode changed in archive: {name}")
                stream = archive.extractfile(member)
                assert stream is not None
                if stream.read(len(LFS_HEADER)) == LFS_HEADER:
                    raise ValueError(f"unmaterialized Git LFS pointer: {name}")
            else:
                raise ValueError(f"unsupported tracked input mode {mode}: {name}")
    if seen != entries.keys():
        raise ValueError(f"tracked inputs missing from archive: {sorted(entries.keys() - seen)}")


def package(repo: Path, ref: str, output: Path) -> dict[str, object]:
    revision = (
        git(repo, "rev-parse", "--verify", "--end-of-options", ref + "^{commit}").decode().strip()
    )
    entries = {}
    for row in git(repo, "ls-tree", "-r", "-z", revision).split(b"\0"):
        if row:
            metadata, name = row.split(b"\t", 1)
            entries[name.decode()] = metadata.split()[0].decode()
    prefix = f"darwin-bootstrap-{revision[:12]}/"
    output = output.resolve()
    metadata_path = output.with_name(output.name + ".json")
    # Never overwrite an old release or the Downloads artifacts being audited.
    if output.exists() or metadata_path.exists():
        raise ValueError("output archive or metadata already exists; choose a new path")
    output.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".darwin-source-", dir=output.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            subprocess.run(
                [
                    "git",
                    "-C",
                    str(repo),
                    "-c",
                    "tar.umask=0022",
                    "archive",
                    "--format=tar.gz",
                    f"--prefix={prefix}",
                    revision,
                ],
                stdout=stream,
                check=True,
            )
        validate_archive(Path(temporary), prefix, entries)
        digest = hashlib.sha256(Path(temporary).read_bytes()).hexdigest()
        metadata = {
            "revision": revision,
            "prefix": prefix,
            "sha256": digest,
            "tracked_files": len(entries),
            "symlinks": sum(mode == "120000" for mode in entries.values()),
            "includes_upstream_tarballs": False,
        }
        # Hard-link publication refuses a concurrent writer rather than replacing it.
        os.link(temporary, output)
        with metadata_path.open("x") as stream:
            json.dump(metadata, stream, indent=2, sort_keys=True)
            stream.write("\n")
        return metadata
    finally:
        os.unlink(temporary)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=ROOT)
    parser.add_argument("--ref", default="HEAD", help="committed revision (default: HEAD)")
    parser.add_argument(
        "--output", required=True, type=Path, help="new .tar.gz path; never overwritten"
    )
    args = parser.parse_args()
    try:
        metadata = package(args.repo, args.ref, args.output)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"source export failed: {error}\n")
    print(json.dumps(metadata, indent=2, sort_keys=True))
    print(f"archive: {args.output}")
    print(f"metadata: {args.output}.json")


if __name__ == "__main__":
    main()
