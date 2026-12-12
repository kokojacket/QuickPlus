"""Copy only the arm64 libraries reachable from a local libmpv build."""

from pathlib import Path
import shutil
import subprocess
import sys


def output(*args):
    return subprocess.check_output(args, text=True)


def vendor(source, destination):
    seen = set()

    def add(name):
        if name in seen:
            return
        seen.add(name)
        src, dst = source / name, destination / name
        if src.resolve().parent != source or not src.is_file():
            raise SystemExit(f"Missing local dependency: {name}")
        arch = output("lipo", "-archs", src).split()
        if "arm64" not in arch:
            raise SystemExit(f"No arm64 slice: {name}")
        if len(arch) > 1:
            subprocess.run(["lipo", src, "-thin", "arm64", "-output", dst], check=True)
        else:
            shutil.copyfile(src, dst)
        dst.chmod(0o755)
        for line in output("otool", "-L", dst).splitlines()[1:]:
            dep = line.strip().split(" (compatibility")[0]
            if dep.startswith(("/System/Library/", "/usr/lib/")):
                continue
            if dep != "@rpath/" + Path(dep).name:
                raise SystemExit(f"Unsupported install name: {dep}")
            add(Path(dep).name)
        for entry in output("otool", "-l", dst).split("cmd LC_RPATH")[1:]:
            path = entry.split("path ", 1)[1].split(" (offset")[0]
            subprocess.run(["install_name_tool", "-delete_rpath", path, dst], check=True)
        subprocess.run(["codesign", "--force", "--sign", "-", dst], check=True,
                       stderr=subprocess.PIPE)

    add("libmpv.2.dylib")
    print(f"Bundled {len(seen)} arm64 libraries")


if __name__ == "__main__":
    vendor(Path(sys.argv[1]).resolve(), Path(sys.argv[2]))
