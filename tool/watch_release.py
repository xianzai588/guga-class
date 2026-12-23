"""把打好的手表安装包整理成发布附件：guga-watch-<版本>.apk 和 guga-watch.json。

Usage: python tool/watch_release.py <app-release.apk> <输出目录>

手表上的「检查更新」只看 guga-watch.json（见 watch/ 里的 Updates.kt）。
版本取自 watch/app/build.gradle.kts，更新内容取自随包的 whatsnew.txt，两处改完再发布。
"""
from hashlib import sha256
from pathlib import Path
import json
import re
import shutil
import sys

root = Path(__file__).resolve().parents[1]


def build(apk: Path, out: Path) -> dict:
    gradle = (root / "watch/app/build.gradle.kts").read_text(encoding="utf-8")
    version = re.search(r'versionName = "(\d+\.\d+\.\d+)"', gradle)[1]
    code = int(re.search(r"versionCode = (\d+)", gradle)[1])
    lines = (root / "watch/app/src/main/res/raw/whatsnew.txt").read_text(encoding="utf-8").splitlines()
    out.mkdir(parents=True, exist_ok=True)
    name = f"guga-watch-{version}.apk"
    shutil.copyfile(apk, out / name)
    data = apk.read_bytes()
    manifest = {
        "version": version,
        "code": code,
        "apk": name,
        "size": len(data),
        "sha256": sha256(data).hexdigest(),
        "notes": [line.strip() for line in lines if line.strip()],
    }
    (out / "guga-watch.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    return manifest


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    print(json.dumps(build(Path(sys.argv[1]), Path(sys.argv[2])), ensure_ascii=False, indent=1))
