import os
import json
import gzip
import shutil
import hashlib
import tarfile
import zipfile
import argparse
import subprocess
import urllib.request
from pathlib import Path

EASYTIER_REPO = "EasyTier/EasyTier"
TARGET_ARCH = "aarch64"
PROJECT_NAME = "easytier"
BIN_DIR = f"./{PROJECT_NAME}/bin"


def latest_release(gh_token: str | None = None) -> tuple[str, str, str]:
    """获取 EasyTier 最新正式版及对应 aarch64 发布资产信息。"""
    headers = {"Accept": "application/vnd.github+json"}
    if gh_token:
        headers["Authorization"] = f"Bearer {gh_token}"

    request = urllib.request.Request(
        f"https://api.github.com/repos/{EASYTIER_REPO}/releases/latest",
        headers=headers,
    )
    with urllib.request.urlopen(request) as resp:
        data: dict = json.load(resp)

    ver = data["tag_name"]  # 形如 v2.6.4
    asset_name = f"easytier-linux-{TARGET_ARCH}-{ver}.zip"
    for asset in data.get("assets", []):
        if asset["name"] == asset_name:
            return ver, asset["browser_download_url"], asset["digest"]

    raise RuntimeError(f"未找到发布资产 {asset_name}")


def local_sha256(fpath: str) -> str:
    h = hashlib.sha256()
    with Path(fpath).open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)

    return h.hexdigest()


def verify(fpath: str, expected_digest: str) -> None:
    # GitHub API 返回的 digest 形如 "sha256:xxxx"
    algo, sep, expected = expected_digest.partition(":")
    if algo != "sha256" or not sep or not expected:
        raise RuntimeError(f"无法解析资产摘要: {expected_digest!r}")

    print("\n校验 SHA256 ...")
    if local_sha256(fpath) != expected:
        raise RuntimeError("SHA256 校验失败，文件可能被篡改")

    print("SHA256 校验通过")


def _progress_hook(block_num: int, block_size: int, total_size: int) -> None:
    """urlretrieve 的进度回调，绘制命令行进度条。"""
    downloaded = block_num * block_size
    if total_size <= 0:
        return

    percent = min(downloaded * 100.0 / total_size, 100.0)
    bar_len = 40
    filled = int(bar_len * percent / 100)
    bar = "#" * filled + "-" * (bar_len - filled)
    print(
        f"\r[{bar}] {percent:5.1f}%  {downloaded}/{total_size} 字节", end="", flush=True
    )


def download(url: str, dld_to: str, digest: str) -> str:
    dld_file = Path(dld_to)
    expected = digest.partition(":")[2]
    if dld_file.exists() and local_sha256(str(dld_file)) == expected:
        print("本地文件已存在且校验通过，跳过下载")
        return str(dld_file)

    print("正在下载 ...")
    dld_file.parent.mkdir(parents=True, exist_ok=True)
    urllib.request.urlretrieve(url, str(dld_file), reporthook=_progress_hook)
    print()  # 结束进度条，换行
    verify(str(dld_file), digest)
    return str(dld_file)


def extract(zip_path: str, extract_to: str) -> str:
    extract_dir = Path(extract_to)
    extract_dir.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(zip_path) as zf:
        zf.extractall(extract_dir)

    print(f"解压完成，文件位于 {extract_dir.absolute()}")
    return str(extract_dir)


def rm_cr():
    if "nt" == os.name:
        print("CRLF 转 LF")
        subprocess.run(
            [
                "bash",
                "-c",
                r"find './' -type f -name '*.sh' -exec sed -i 's/\r$//' {} \;",
            ],
            check=True,
        )


def pack(module_name: str):
    print("打包中...")
    output = f"{module_name}.tar.gz"
    root = Path(module_name)
    paths = sorted((root, *root.rglob("*")), key=lambda path: path.as_posix())
    with open(output, "wb") as output_file:
        with gzip.GzipFile(
            filename="", mode="wb", fileobj=output_file, mtime=0
        ) as gzip_file:
            with tarfile.open(
                fileobj=gzip_file, mode="w", format=tarfile.GNU_FORMAT
            ) as archive:
                for path in paths:
                    info = archive.gettarinfo(str(path), arcname=path.as_posix())
                    info.mtime = 0
                    info.uid = 0
                    info.gid = 0
                    info.uname = ""
                    info.gname = ""
                    if info.isfile():
                        with path.open("rb") as file:
                            archive.addfile(info, file)
                    else:
                        archive.addfile(info)

    print(f"打包完成, 输出 {output}")


def build(gh_token: str | None = None):
    try:
        ver, download_url, digest = latest_release(gh_token)
        version = ver[1:] if ver.startswith("v") else ver  # v2.6.4 -> 2.6.4
        cache_dir = Path("./__pycache__")
        cache_dir.mkdir(parents=True, exist_ok=True)
        zip_path = str(cache_dir / f"easytier-linux-{TARGET_ARCH}-v{ver}.zip")
        zip_path = download(download_url, zip_path, digest)
        extract_dir = extract(zip_path, str(cache_dir))
        # 压缩包内目录：easytier-linux-aarch64/{easytier-core,easytier-cli}
        src_root = Path(extract_dir) / f"easytier-linux-{TARGET_ARCH}"
        bin_dir = Path(BIN_DIR)
        bin_dir.mkdir(parents=True, exist_ok=True)
        for name in ("easytier-core", "easytier-cli"):
            src = src_root / name
            if not src.is_file():
                raise FileNotFoundError(f"压缩包中缺少 {name}")

            dst = bin_dir / name
            if dst.exists():
                dst.unlink()

            shutil.copy2(src, dst)
            os.chmod(dst, 0o755)
            print(f"已更新 {dst}")

        with open(f"./{PROJECT_NAME}/version", "w", encoding="utf-8") as f:
            f.write(version)

        rm_cr()
        pack(PROJECT_NAME)

    except Exception as e:
        print(f"组建出错: {e}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Build the EasyTier plugin package")
    parser.add_argument(
        "--gh-token",
        "--gh_token",
        dest="gh_token",
        default=None,
        help="Optional GitHub token for authenticated API requests",
    )
    args = parser.parse_args()
    build(args.gh_token)
