"""把一个 GitHub Release 的附件同步到 Gitee 同名 Release，已有的跳过，可反复补跑。

Usage: GITEE_TOKEN=… GITEE_REPO=owner/repo python tool/sync_gitee_release.py <标签> <附件目录> <说明文件> [提交]

单个文件上传卡住会超时重试；重试前重新查一遍已有附件，避免重复上传。
安装包先传，校验清单最后传：App 看到清单时安装包一定已经在了。
"""
from pathlib import Path
import json
import os
import subprocess
import sys
import time

API = os.environ.get("GITEE_API", "https://gitee.com/api/v5")
TIMEOUT = int(os.environ.get("GITEE_UPLOAD_TIMEOUT", "240"))
ATTEMPTS = 4


def curl(*args: str, timeout: int = 60):
    """返回解析后的 JSON；失败时抛出不含令牌的错误。"""
    done = subprocess.run(
        ["curl", "-sS", "--fail-with-body", "--connect-timeout", "20", "--max-time", str(timeout), *args],
        capture_output=True, text=True, encoding="utf-8", errors="replace")
    if done.returncode:
        token = os.environ["GITEE_TOKEN"]
        raise RuntimeError(f"curl {done.returncode}: {done.stderr} {done.stdout[:300]}".replace(token, "***").strip())
    return json.loads(done.stdout or "null")


def retry(what: str, action):
    for attempt in range(1, ATTEMPTS + 1):
        try:
            return action()
        except (RuntimeError, ValueError) as error:
            print(f"::warning::{what}第 {attempt} 次失败：{error}", flush=True)
            if attempt == ATTEMPTS:
                raise SystemExit(f"{what}失败")
            time.sleep(min(5 * attempt, TIMEOUT))


def ordered(folder: Path) -> list[Path]:
    files = [*sorted(folder.glob("*.apk")), *sorted(folder.glob("*.ipa"))]
    return files + [folder / "guga-watch.json", folder / "SHA256SUMS.txt"]


def main(tag: str, folder: Path, notes: Path, commit: str) -> None:
    token = os.environ["GITEE_TOKEN"]
    base = f"{API}/repos/{os.environ['GITEE_REPO']}/releases"
    auth = ["--form-string", f"access_token={token}"]
    files = ordered(folder)
    missing = [f.name for f in files if not f.is_file()]
    if missing:
        raise SystemExit(f"附件目录缺少：{missing}")

    def release():
        found = curl(f"{base}/tags/{tag}?access_token={token}")
        if found and found.get("id"):
            return found["id"]
        return curl("-X", "POST", base, *auth, "--form-string", f"tag_name={tag}",
                    "--form-string", f"name=咕嘎课程表 {tag.removeprefix('v')}", "-F", f"body=<{notes.as_posix()}",
                    "--form-string", f"prerelease={'true' if '-' in tag else 'false'}",
                    "--form-string", f"target_commitish={commit}")["id"]

    attach = f"{base}/{retry('查询或创建 Release ', release)}/attach_files"

    def existing() -> dict[str, int]:
        return {a["name"]: a["size"] for a in curl(f"{attach}?access_token={token}&per_page=100") or []}

    def upload(file: Path):
        if file.name in existing():
            print(f"已有 {file.name}", flush=True)
            return
        print(f"上传 {file.name}", flush=True)
        curl("-X", "POST", attach, *auth, "-F", f"file=@{file.as_posix()}", timeout=TIMEOUT)

    for file in files:
        retry(f"上传 {file.name} ", lambda: upload(file))

    have = retry("核对附件", existing)
    wrong = [f.name for f in files if have.get(f.name) != f.stat().st_size]
    if wrong:
        raise SystemExit(f"Gitee 上缺少或大小不符：{wrong}")
    print(f"Gitee 附件齐全：{len(files)} 个")


if __name__ == "__main__":
    if len(sys.argv) not in (4, 5):
        raise SystemExit(__doc__)
    main(sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4] if len(sys.argv) == 5 else "main")
