#!/usr/bin/env python3
"""Build the private, relocatable editing runtime in a fresh app staging directory."""
import hashlib
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".build/office-runtime-downloads"
PYTHON = "3.12.16"
RELEASE = "20261124"
INPUTS = {
    "arm64": ("aarch64", "9d6d9d0d85feda3f9cb4eb3e048f0fed21ed280feda087927eaa4fbc7124826f",
              "39/4b/f2ed53d83aa44ac19599ac0a54897f867fafb95f406980d1e24083f8cbe3/pillow-13.0.0-cp312-cp312-macosx_11_0_arm64.whl",
              "fc481f742ccda20e9ed760b8f978dff50f2a4e9bc253ac167fb0a05b0783ef52"),
    "x86_64": ("x86_64", "6d7ef4efa1adf65f312e6e865040ce03ef8a4bd7e1b45415193295c9ffc0dbdd",
               "7a/b8/58d79332229482eb0d27c82973850808c19d37e5bdc14443d3417bd373f5/pillow-13.0.0-cp312-cp312-macosx_10_13_x86_64.whl",
               "67c8d44ad89fa7eb88de5d6ef6199b1e03dd24974f85a67639fc8badb801fe79"),
}


def checksum(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def fetch(url, name, digest):
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / name
    if path.is_file() and checksum(path) == digest:
        return path
    with tempfile.TemporaryDirectory(dir=CACHE) as staging:
        download = Path(staging) / name
        subprocess.run(["curl", "--fail", "--location", "--silent", "--show-error", "--retry", "2",
                        "--output", str(download), url], check=True)
        if checksum(download) != digest:
            raise ValueError(f"SHA-256 mismatch: {name}")
        os.replace(download, path)
    return path


def assemble(destination):
    arch, digest, wheel, wheel_digest = INPUTS[platform.machine()]
    name = f"cpython-{PYTHON}+{RELEASE}-{arch}-apple-darwin-install_only_stripped.tar.gz"
    archive = fetch(f"https://github.com/astral-sh/python-build-standalone/releases/download/{RELEASE}/{name}", name, digest)
    pillow = fetch("https://files.pythonhosted.org/packages/" + wheel, Path(wheel).name, wheel_digest)
    notices = fetch(f"https://codeload.github.com/astral-sh/python-build-standalone/tar.gz/refs/tags/{RELEASE}",
                    f"python-build-standalone-{RELEASE}.tar.gz", "681b8cbee298230348ff774c20dab36e6d849c8974be0bda5c3df8677bf52488")
    destination.mkdir()
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["tar", "-xzf", str(archive), "-C", tmp], check=True)
        source = Path(tmp) / "python"
        executable = destination / "bin/python3.12"
        executable.parent.mkdir()
        shutil.copy2(source / "bin/python3.12", executable)
        library = destination / "lib/python3.12"
        shutil.copytree(source / "lib/python3.12", library, ignore=shutil.ignore_patterns(
            "site-packages", "__pycache__", "ensurepip", "idlelib", "tkinter", "_tkinter.*.so", "config-3.12-darwin"))
        if "libpython3.12.dylib" in subprocess.check_output(["otool", "-L", str(executable)], text=True):
            shutil.copy2(source / "lib/libpython3.12.dylib", library.parent)
        with ZipFile(pillow) as package:
            package.extractall(library / "site-packages")
    licenses = destination / "notices"
    licenses.mkdir()
    with tarfile.open(notices) as package:
        for item in package.getmembers():
            path = Path(item.name)
            if len(path.parts) == 2 and path.name.startswith("LICENSE") and item.isfile():
                (licenses / path.name).write_bytes(package.extractfile(item).read())
    identity = os.environ.get("PPT_CURSOR_SIGN_IDENTITY") or "-"
    signing = ["codesign", "--force", "--sign", identity]
    if identity != "-":
        signing += ["--options", "runtime", "--timestamp"]
    # Sign nested native code first, then build-app signs the enclosing bundle.
    for binary in [*sorted(destination.rglob("*.dylib")), *sorted(destination.rglob("*.so")), executable]:
        subprocess.run(signing + [str(binary)], check=True)
    subprocess.run([str(executable), "-IsB", "-c", "import ssl; from PIL import Image; Image.new('RGB',(1,1)).load()"], check=True)


if __name__ == "__main__":
    assemble(Path(sys.argv[1]))
