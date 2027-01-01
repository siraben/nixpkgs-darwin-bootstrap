#!/usr/bin/env python3
"""Collect static review evidence with one evaluation of the flake."""

import json
import re
import subprocess
import sys
from pathlib import Path


def closure(graph, root):
    """Follow store references, including source paths as well as derivations."""
    seen, todo = set(), [root]
    while todo:
        path = todo.pop()
        if path not in seen:
            seen.add(path)
            todo.extend(graph[path]["references"])
    return sorted(seen)


def collect(out, system, flake):
    # Time the path to GNU Hello. Audit the independent consumers too.
    timed = Path("scripts/nix-bootstrap-stages.txt").read_text().split()
    # Earlier revisions kept both groups in the same list.
    extras_file = Path("scripts/nix-bootstrap-extras.txt")
    extras = extras_file.read_text().split() if extras_file.exists() else []
    stages = timed + extras
    if system == "aarch64-darwin":
        stages.extend(
            "native-" + name
            for name in (
                "hex0",
                "hex1",
                "hex2",
                "m0",
                "catm",
                "macho",
                "cc",
                "return42",
                "m2",
                "expand-response-params",
            )
        )
    if (
        not timed
        or len(set(stages)) != len(stages)
        or any(not re.fullmatch(r"[A-Za-z0-9._+-]+", name) for name in stages)
    ):
        raise ValueError("missing, duplicate or invalid stage names")

    names = " ".join(json.dumps(s) for s in stages)
    # Fixed-output derivations can carry only a digest in the on-disk
    # record. Ask Nix for each path, including outputs still to be built.
    expression = f"""
        pkgs: map (name:
          let package = builtins.getAttr name pkgs;
          in {{
            inherit (package) drvPath;
            outputs = if package ? outputs
              then map (key: (builtins.getAttr key package).outPath) package.outputs
              else [ package.outPath ];
          }}
        ) [ {names} ]
    """
    log = out / "derivations/eval.stderr"
    with log.open("w") as stderr:
        result = subprocess.run(
            [
                "nix",
                "eval",
                "--json",
                "--no-update-lock-file",
                "--option",
                "allow-import-from-derivation",
                "false",
                f"{flake}#packages.{system}",
                "--apply",
                expression,
            ],
            stdout=subprocess.PIPE,
            stderr=stderr,
            check=False,
        )
    if result.returncode or re.search(
        "without a proper context|will not have a correct store reference", log.read_text()
    ):
        raise ValueError(f"Nix evaluation failed or lost store context. See {log}")
    packages = json.loads(result.stdout)
    drvs = [package["drvPath"] for package in packages]
    if len(drvs) != len(stages):
        raise ValueError("incomplete flake evaluation")

    raw = json.loads(subprocess.check_output(["nix", "derivation", "show", *drvs]))
    # Newer Nix wraps the result and uses paths relative to the store.
    wrapped = "derivations" in raw
    records = raw["derivations"] if wrapped else raw
    graph = json.loads(
        subprocess.check_output(
            ["nix", "path-info", "--recursive", "--json", "--json-format", "1", *drvs]
        )
    )
    if extras:
        by_name = dict(zip(stages, drvs))
        comparison = set(closure(graph, by_name["gnu-hello-hash-comparison"]))
        for stage in timed + extras:
            if (by_name[stage] in comparison) != (stage in timed):
                raise ValueError(f"wrong timing list for {stage}. Check the GNU Hello inputs")

    outputs = {}
    for stage, drv, package in zip(stages, drvs, packages):
        key = Path(drv).name if wrapped else drv
        record = records[key]
        data = {key: record}
        if wrapped:
            data = {"version": raw["version"], "derivations": data}
        paths = package["outputs"]
        if not paths or len(paths) != len(record["outputs"]):
            raise ValueError(f"incomplete output list for {stage}")
        outputs[stage] = paths
        (out / f"derivations/{stage}.json").write_text(json.dumps(data, sort_keys=True) + "\n")
        (out / f"closures/{stage}.txt").write_text("\n".join(closure(graph, drv)) + "\n")

    paths = sorted({p for group in outputs.values() for p in group})
    missing = set(
        subprocess.check_output(
            ["nix-store", "--check-validity", "--print-invalid", *paths], text=True
        ).splitlines()
    )
    with (out / "nix-stages.tsv").open("w") as report:
        print("stage\tderivation\toutputs_valid\tclosure_file", file=report)
        for stage, drv in zip(stages, drvs):
            valid = int(missing.isdisjoint(outputs[stage]))
            print(stage, drv, valid, f"closures/{stage}.txt", sep="\t", file=report)


if __name__ == "__main__":
    try:
        collect(Path(sys.argv[1]), *sys.argv[2:])
    except (KeyError, ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit(f"could not collect Nix evidence: {exc}")
