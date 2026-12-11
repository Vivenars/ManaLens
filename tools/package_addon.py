"""Build a deterministic install ZIP containing only the addon's runtime files."""
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
import hashlib

ROOT = Path(__file__).resolve().parents[1]
NAME = "ManaLens"
ADDON = ROOT / NAME


def main():
    toc = (ADDON / f"{NAME}_Camelot.toc").read_text(encoding="utf-8")
    assert toc == (ADDON / f"{NAME}.toc").read_text(encoding="utf-8")
    version = next(line.partition(":")[2].strip() for line in toc.splitlines()
                   if line.startswith("## Version:"))
    files = [f"{NAME}.toc", f"{NAME}_Camelot.toc", "LICENSE-PrettyTooltip"]
    files += [line.strip() for line in toc.splitlines() if line and not line.startswith("#")]
    assert len(files) == len(set(files))
    dest = ROOT / "dist" / f"{NAME}-{version}.zip"
    dest.parent.mkdir(exist_ok=True)
    with ZipFile(dest, "w") as archive:
        for name in files:
            assert Path(name).name == name
            info = ZipInfo(f"{NAME}/{name}")
            info.compress_type = ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, (ADDON / name).read_bytes())
    with ZipFile(dest) as archive:
        assert archive.testzip() is None
        for name in files:
            assert archive.read(f"{NAME}/{name}") == (ADDON / name).read_bytes()
    print(f"{dest.name}  {dest.stat().st_size} bytes  SHA-256 {hashlib.sha256(dest.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    main()
