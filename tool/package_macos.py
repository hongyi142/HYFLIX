#!/usr/bin/env python3
"""Package a built HYFLIX macOS app using the branded Finder layout."""

import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

WINDOW_WIDTH = 768
WINDOW_HEIGHT = 512
APP_NAME = "HYFLIX.app"
ICON_LOCATIONS = {APP_NAME: (184, 234), "Applications": (584, 234)}
WALLPAPER = Path(__file__).resolve().parents[1] / "macos/installer/background@2x.png"


def build(app: Path, output: Path) -> None:
    import dmgbuild
    from ds_store import DSStore

    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".hyflix-dmg-", dir=output.parent) as directory:
        work = Path(directory)
        background = work / "background.png"
        shutil.copyfile(WALLPAPER, work / WALLPAPER.name)
        subprocess.run(
            ["/usr/bin/sips", "-z", str(WINDOW_HEIGHT), str(WINDOW_WIDTH),
             WALLPAPER, "--out", background],
            check=True,
        )
        image = work / "hyflix-macos.dmg"
        dmgbuild.build_dmg(
            str(image),
            "HYFLIX",
            settings={
                "format": "UDZO",
                "filesystem": "HFS+",
                "files": [(str(app), APP_NAME)],
                "symlinks": {"Applications": "/Applications"},
                "hide_extensions": [APP_NAME],
                "background": str(background),
                "window_rect": ((120, 95), (WINDOW_WIDTH, WINDOW_HEIGHT)),
                "icon_locations": ICON_LOCATIONS,
                "icon_size": 128,
                "text_size": 14,
            },
        )

        mount = work / "mounted"
        mount.mkdir()
        subprocess.run(["/usr/bin/hdiutil", "verify", image], check=True)
        subprocess.run(
            ["/usr/bin/hdiutil", "attach", image, "-readonly", "-nobrowse",
             "-noautoopen", "-mountpoint", mount],
            check=True,
        )
        try:
            if (mount / "Applications").readlink() != Path("/Applications"):
                raise RuntimeError("The Applications shortcut has the wrong destination.")
            subprocess.run(
                ["/usr/bin/codesign", "--verify", "--deep", "--strict", mount / APP_NAME],
                check=True,
            )
            with DSStore.open(str(mount / ".DS_Store"), "r") as store:
                for name, position in ICON_LOCATIONS.items():
                    if store[name]["Iloc"] != position:
                        raise RuntimeError(f"Finder saved an unexpected position for {name}.")
                if store["."]["icvp"]["backgroundType"] != 2:
                    raise RuntimeError("Finder did not save an image background.")
            if not (mount / ".background.tiff").is_file():
                raise RuntimeError("The Retina wallpaper is missing from the disk image.")
        finally:
            subprocess.run(["/usr/bin/hdiutil", "detach", mount], check=True)
        image.replace(output)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="path to the built macOS .app bundle")
    parser.add_argument("output", type=Path, help="output .dmg path")
    args = parser.parse_args()
    if sys.platform != "darwin":
        parser.error("DMG packaging requires macOS.")
    app = args.app.resolve()
    if app.suffix != ".app" or not (app / "Contents/Info.plist").is_file():
        parser.error(f"{app} is not a macOS app bundle.")
    if args.output.suffix != ".dmg":
        parser.error("the output filename must end in .dmg.")
    build(app, args.output.resolve())


if __name__ == "__main__":
    main()
