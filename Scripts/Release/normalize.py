from pathlib import Path
import subprocess as sp
prefix=Path("prefix/lib").resolve()
for file in prefix.glob("*.dylib"):
    if file.is_symlink():continue
    soname=file.name.split(".")
    identity=soname[0]+"."+soname[1]+".dylib"
    args=["install_name_tool","-id","@rpath/"+identity]
    for line in sp.check_output(["otool","-L",file],text=True).splitlines()[2:]:
        path=line.strip().split(" (compatibility")[0]
        if path.startswith(str(prefix)+"/") or path.startswith("@rpath/"):
            parts=Path(path).name.split(".")
            replacement="@rpath/"+parts[0]+"."+parts[1]+".dylib"
            if replacement!=path: args.extend(["-change",path,replacement])
    sp.run([*args,file],check=True)
