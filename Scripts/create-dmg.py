#!/usr/bin/env python3
"""Package an already verified Sesame.app into a drag-to-install DMG via dmgbuild."""

import argparse
import json
import subprocess
import sys
from importlib.metadata import PackageNotFoundError, version as package_version
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def package(app: Path, output: Path | None, volume_name: str | None) -> Path:
    app = app.resolve()
    if not app.is_dir() or app.name != "Sesame.app":
        raise ValueError("Input must be Sesame.app")

    manifest = json.loads((ROOT / "Config/Release/manifest.json").read_text(encoding="utf-8"))
    app_version = manifest["version"]

    if output is None:
        build_dir = ROOT / "build"
        if build_dir.is_symlink():
            raise ValueError("build directory must not be a symlink")
        output = build_dir / f"Sesame.{app_version}.dmg"
    else:
        output = output.resolve()

    if output.exists() or output.is_symlink():
        raise ValueError(f"Refusing to overwrite existing DMG: {output}")

    if sys.platform != "darwin" or sys.version_info < (3, 10):
        raise ValueError("DMG packaging requires macOS and Python 3.10+")

    if package_version("dmgbuild") != "1.6.7":
        raise ValueError("Install dmgbuild==1.6.7 in the packaging environment")

    output.parent.mkdir(parents=True, exist_ok=True)
    title = volume_name or f"Sesame {app_version}"
    subprocess.run(
        [
            sys.executable,
            "-m",
            "dmgbuild",
            "-s",
            str(ROOT / "Config/DMG/settings.py"),
            "-D",
            f"app={app}",
            title,
            str(output),
        ],
        check=True,
    )
    print(output)
    return output


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="Path to verified Sesame.app")
    parser.add_argument("--output", type=Path, default=None, help="Output DMG path")
    parser.add_argument("--title", type=str, default=None, help="DMG volume title")
    args = parser.parse_args()
    try:
        package(args.app, args.output, args.title)
        return 0
    except (ValueError, OSError, ImportError, PackageNotFoundError, subprocess.CalledProcessError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
