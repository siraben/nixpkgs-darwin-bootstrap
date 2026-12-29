#!/usr/bin/env python3
"""Check which GCC 4.6 front ends the installed C and C++ drivers actually select."""

from __future__ import annotations

import argparse
import csv
import hashlib
import os
import stat
import subprocess
from collections import Counter
from collections.abc import Callable
from pathlib import Path


def arguments() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--producer", type=Path, required=True)
    parser.add_argument("--consumer", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    return parser.parse_args()


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def magic_prefix(prefix: bytes) -> str:
    if prefix.startswith(b"\x7fELF"):
        return "ELF"
    if prefix[:4] in {b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf"}:
        return "Mach-O-64"
    if prefix.startswith(b"!<arch>\n"):
        return "archive"
    if prefix.startswith(b"#!"):
        return "script"
    return "other"


def magic(path: Path) -> str:
    with path.open("rb") as stream:
        return magic_prefix(stream.read(8))


def classify(relative: Path, source_exists: Callable[[Path], bool]) -> str | None:
    text = relative.as_posix()
    suffix = relative.suffix
    name = relative.name
    if text.startswith("build/") and suffix == ".o":
        return "generator-object"
    if text.startswith("build/gen") and suffix not in {".c", ".h", ".o"}:
        return "generator-executable"
    if suffix == ".o":
        if text.startswith("cp/"):
            return "cxx-frontend-object"
        if text.startswith("c-family/"):
            return "c-family-object"
        return "backend-object"
    if suffix == ".a":
        return "backend-archive"
    if text.startswith(("include/", "include-fixed/")) and suffix == ".h":
        return "staged-compiler-header"
    if name in {
        "gengtype-lex.c",
        "gtype-desc.c",
        "gtype-desc.h",
        "min-insn-modes.c",
        "options.c",
        "options.h",
    } or name.startswith(("gtype-", "gt-", "insn-")):
        return "generated-source-or-header"
    if suffix in {".c", ".h", ".inc"} and not source_exists(relative):
        return "generated-source-or-header"
    if text.startswith("build/gen") or name.startswith(("insn-", "gt-")):
        return "generated-artifact"
    return None


def inventory_directory(root: Path) -> dict[str, dict[str, object]]:
    build_root = root / "share/darwin-bootstrap/work/build/gcc"
    source_root = root / "share/darwin-bootstrap/work/src/gcc"
    if not build_root.is_dir() or not source_root.is_dir():
        raise SystemExit(f"incomplete retained GCC tree under {root}")
    result: dict[str, dict[str, object]] = {}
    for directory, names, files in os.walk(build_root):
        names.sort()
        files.sort()
        base = Path(directory)
        for name in files:
            path = base / name
            relative = path.relative_to(build_root)
            artifact_class = classify(
                relative, lambda item: (source_root / item).exists()
            )
            if artifact_class is None:
                continue
            if path.is_symlink() and artifact_class in {
                "generated-source-or-header",
                "staged-compiler-header",
            }:
                continue
            link_target = os.readlink(path) if path.is_symlink() else ""
            resolved = path.resolve(strict=False)
            target_exists = resolved.is_file()
            details: dict[str, object] = {
                "class": artifact_class,
                "path": relative.as_posix(),
                "kind": "symlink" if path.is_symlink() else "file",
                "link_target": link_target,
                "bytes": resolved.stat().st_size if target_exists else 0,
                "mode": f"{stat.S_IMODE(path.lstat().st_mode):04o}",
                "magic": magic(resolved) if target_exists else "dangling-symlink",
                "sha256": sha256(resolved) if target_exists else "",
            }
            result[relative.as_posix()] = details
    return result


def selected_compilers(producer: Path, consumer: Path) -> dict[str, Path]:
    """Ask each installed driver for its program, following links to the producer."""
    gcc = producer / "share/darwin-bootstrap/work/build/gcc"
    result = {}
    for driver, frontend, program in (
        ("gcc", "cc1", "xgcc"),
        ("g++", "cc1plus", "g++"),
    ):
        wrapper = consumer / "bin" / driver
        name = subprocess.check_output(
            [str(wrapper), f"-print-prog-name={frontend}"], text=True
        ).strip()
        selected = Path(name)
        if not selected.is_absolute():
            raise SystemExit(f"{driver} did not resolve {frontend}: {name!r}")
        for component in (frontend, program):
            path = selected.parent / component
            if not path.is_file() or not path.samefile(gcc / component):
                raise SystemExit(f"{driver} selected a different {component}: {path}")
            result[component] = path
        result[f"bin/{driver}"] = wrapper
    return result


def main() -> None:
    args = arguments()
    programs = selected_compilers(args.producer, args.consumer)
    artifacts = inventory_directory(args.producer)
    counts = Counter(row["class"] for row in artifacts.values())
    for required in ("backend-object", "cxx-frontend-object", "generator-executable"):
        if not counts[required]:
            raise SystemExit(f"missing {required} in {args.producer}")
    for name in ("libstdc++.a", "libsupc++.a"):
        path = args.consumer / "lib" / name
        if magic(path) != "archive":
            raise SystemExit(f"missing C++ archive: {path}")
        programs[name] = path

    args.output.mkdir(parents=True, exist_ok=False)
    with (args.output / "artifacts.tsv").open(
        "w", newline="", encoding="utf-8"
    ) as stream:
        fields = [
            "class",
            "path",
            "kind",
            "link_target",
            "bytes",
            "mode",
            "magic",
            "sha256",
        ]
        writer = csv.DictWriter(
            stream, fieldnames=fields, delimiter="\t", lineterminator="\n"
        )
        writer.writeheader()
        writer.writerows(artifacts[key] for key in sorted(artifacts))

    with (args.output / "compiler-components.tsv").open(
        "w", newline="", encoding="utf-8"
    ) as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n")
        writer.writerow(["component", "selected", "resolved", "magic", "sha256"])
        for name, path in sorted(programs.items()):
            writer.writerow(
                [name, path, path.resolve(strict=True), magic(path), sha256(path)]
            )

    print(f"Verified both front ends from {args.producer}")
    for category, count in sorted(counts.items()):
        print(f"{count:5} {category}")


if __name__ == "__main__":
    main()
