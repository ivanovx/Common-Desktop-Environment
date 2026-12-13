#!/usr/bin/env python3
"""Report build and installed Motif provenance for the FreeBSD ports job."""
import argparse
import json
from pathlib import Path
import re
import subprocess


def command(*args):
    return subprocess.check_output(args, text=True)


def provider(path):
    origin = command("pkg", "which", "-qo", path).strip()
    name, version = command("pkg", "query", "%n %v", origin).split()
    base, _, epoch = version.partition(",")
    upstream, _, revision = base.partition("_")
    return dict(name=name, full_version=version, upstream_version=upstream,
                epoch=epoch or "0", package_release=revision or "0", origin=origin,
                metadata=command("pkg", "info", origin))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phase", required=True, choices=("build", "install"))
    parser.add_argument("--output-dir", required=True, type=Path)
    args = parser.parse_args()
    localbase = Path(command("make", "-V", "LOCALBASE").strip())
    header = localbase / "include/Xm/Xm.h"
    macros = command("cc", "-dM", "-E", "-x", "c", "-I", localbase / "include",
                     "-include", "Xm/Xm.h", "/dev/null")
    declarations = re.findall(
        r"^#define (Xm(?:VERSION|REVISION|UPDATE_LEVEL|VERSION_STRING)) (.+)$", macros, re.M)
    values = dict(declarations)
    motif_version = ".".join(values[key] for key in ("XmVERSION", "XmREVISION", "XmUPDATE_LEVEL"))
    header_version = "\n".join(f"#define {key} {value}" for key, value in declarations)

    linkage = ""
    if args.phase == "install":
        dtwm = Path(command("make", "-V", "DT_PREFIX").strip()) / "bin/dtwm"
        dependencies = command("ldd", dtwm)
        (args.output_dir / "dtwm-ldd.txt").write_text(dependencies)
        match = re.search(r"^\s*(libXm\.so(?:\.\d+)*\s+=>\s+(/\S+))", dependencies, re.M)
        if not match:
            raise SystemExit(f"No resolved libXm dependency in ldd output for {dtwm}")
        linkage, library = match.groups()
        library = Path(library).resolve(strict=True)
    else:
        library = (localbase / "lib/libXm.so").resolve(strict=True)

    pkg = provider(library)
    header_pkg = provider(header)
    revision = command("git", "rev-parse", "HEAD").strip()
    report = dict(phase=args.phase, library=str(library), provider=pkg,
                  motif_version=motif_version, header=str(header), header_provider=header_pkg,
                  header_version_macros=header_version, freebsd_ports_revision=revision)
    # Keep the headings and common fields in the same order as Arch package CI.
    rows = [
        ("Motif package", pkg["name"]),
        ("Package version", pkg["full_version"]),
        ("Epoch", pkg["epoch"]),
        ("Motif version", motif_version),
        ("Package release", pkg["package_release"]),
        ("Library", str(library)),
        ("FreeBSD ports revision", revision),
        ("Port origin", pkg["origin"]),
        ("Header package", f"{header_pkg['name']} {header_pkg['full_version']}"),
    ]
    details = pkg["metadata"]
    if header_pkg["origin"] != pkg["origin"]:
        details += "\nHeader package metadata:\n" + header_pkg["metadata"]
    details += f"\nXm.h version:\n{header_version}\n"
    if args.phase == "install":
        build = json.loads((args.output_dir / "motif-build.json").read_text())
        previous = build["provider"]
        matches = all(pkg[k] == previous[k] for k in ("name", "full_version", "origin"))
        matches = matches and motif_version == build["motif_version"] and str(library) == build["library"]
        report.update(build_provider=previous, matches_build=matches, dtwm_libxm=linkage)
        rows.extend([("Build package", f"{previous['name']} {previous['full_version']}"),
                     ("Matches build", "yes" if matches else "no")])
        details += f"\ndtwm libXm:\n{linkage}\n"

    label = "Build" if args.phase == "build" else "Installed"
    text = f"Motif: {label}\n\n" + "".join(f"{key}: {value}\n" for key, value in rows) + "\n" + details
    markdown = f"### Motif: {label}\n\n| Field | Value |\n|---|---|\n"
    markdown += "".join(f"| {key} | {value} |\n" for key, value in rows)
    markdown += f"\n<details>\n<summary>Package details</summary>\n\n~~~text\n{details}~~~\n\n</details>\n"
    stem = args.output_dir / f"motif-{args.phase}"
    stem.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n")
    stem.with_suffix(".txt").write_text(text)
    stem.with_suffix(".md").write_text(markdown)
    print(text, end="")


if __name__ == "__main__":
    main()
