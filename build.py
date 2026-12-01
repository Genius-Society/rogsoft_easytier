#!/usr/bin/env python3
"""构建 Koolshare HND 离线安装包；默认使用工程自带核心，无网络依赖。"""

import argparse
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import re
import stat
import struct
import tarfile
import time
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parent
PACKAGE = ROOT / "easytier"
EPOCH = 1796083200


def sha(data):
    return hashlib.sha256(data).hexdigest()


def fetch_vendor(manifest):
    """仅下载固定版本、固定 SHA256；不自动追踪 latest。"""
    missing_bins = any(
        not (PACKAGE / "bin" / name).exists()
        for name in ("easytier-core", "easytier-cli")
    )
    if missing_bins:
        with urllib.request.urlopen(manifest["asset_url"], timeout=90) as response:
            data = response.read()
        if sha(data) != manifest["asset_sha256"]:
            raise ValueError("上游发行 ZIP 校验失败")
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            for name in ("easytier-core", "easytier-cli"):
                dest = PACKAGE / "bin" / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(archive.read("easytier-linux-aarch64/" + name))
    source = ROOT / "vendor/EasyTier-v2.6.4-source.tar.gz"
    if not source.exists():
        with urllib.request.urlopen(manifest["source_url"], timeout=90) as response:
            data = response.read()
        if sha(data) != manifest["files"][source.relative_to(ROOT).as_posix()]:
            raise ValueError("上游源码校验失败")
        source.write_bytes(data)


def verify(manifest):
    for name, expected in manifest["files"].items():
        path = ROOT / name
        if not path.is_file() or sha(path.read_bytes()) != expected:
            raise ValueError(
                f"上游文件缺失或校验失败：{name}；可用 --fetch 补充缺失文件"
            )
    for name in ("easytier-core", "easytier-cli"):
        data = (PACKAGE / "bin" / name).read_bytes()
        if (
            data[:6] != b"\x7fELF\x02\x01"
            or struct.unpack_from("<H", data, 18)[0] != 183
        ):
            raise ValueError(f"{name} 必须为 AArch64 ELF64 little-endian")
        phoff = struct.unpack_from("<Q", data, 32)[0]
        phsize, phnum = struct.unpack_from("<HH", data, 54)
        if any(
            struct.unpack_from("<I", data, phoff + i * phsize)[0] == 3
            for i in range(phnum)
        ):
            raise ValueError(f"{name} 带动态加载器，不能直接用于目标固件")


def entries():
    result = {}
    for path in sorted(PACKAGE.rglob("*")):
        if path.is_symlink():
            raise ValueError(f"安装目录不允许软链接：{path}")
        if not path.is_file():
            continue
        rel = path.relative_to(PACKAGE).as_posix()
        data = path.read_bytes()
        if path.suffix in (".py", ".sh", ".asp", ".js", ".md") or path.name in (
            "version",
            ".valid",
        ):
            data = data.replace(b"\r\n", b"\n")
        result[rel] = (data, 0o755 if data.startswith((b"#!", b"\x7fELF")) else 0o644)
    required = [
        "install.sh",
        "uninstall.sh",
        "scripts/easytier_config.sh",
        "scripts/easytier_lib.sh",
        "init.d/S99easytier.sh",
        "init.d/N99easytier.sh",
        "webs/Module_easytier.asp",
        "res/easytier.js",
        "res/icon-easytier.png",
        "bin/easytier-core",
        "bin/easytier-cli",
    ]
    for rel in required:
        if rel not in result:
            raise ValueError(f"缺少安装文件：{rel}")
    if result[".valid"][0].strip() != b"hnd":
        raise ValueError(".valid 须为 hnd")
    result["md5sumS"] = (
        "".join(
            f"{hashlib.md5(data).hexdigest()}  {rel}\n"
            for rel, (data, _) in sorted(result.items())
        ).encode(),
        0o644,
    )
    return result


def pack_install(dest, files, epoch):
    with dest.open("wb") as raw, gzip.GzipFile(
        filename="", mode="wb", fileobj=raw, mtime=epoch
    ) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            dirs = {"easytier"}
            for rel in files:
                dirs.update(
                    p.as_posix()
                    for p in Path("easytier", rel).parents
                    if p.as_posix() != "."
                )
            for name in sorted(dirs):
                info = tarfile.TarInfo(name)
                info.type, info.mode, info.mtime = tarfile.DIRTYPE, 0o755, epoch
                archive.addfile(info)
            for rel, (data, mode) in sorted(files.items()):
                info = tarfile.TarInfo("easytier/" + rel)
                info.mode, info.mtime, info.size = mode, epoch, len(data)
                archive.addfile(info, io.BytesIO(data))


def pack_source(dest, install, epoch, output):
    excluded = {".git", "__pycache__", "dist", ".test-output", ".pytest_cache"}
    with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:

        def add(path, name):
            info = zipfile.ZipInfo("rogsoft_easytier/" + name, time.gmtime(epoch)[:6])
            data = path.read_bytes()
            info.create_system, info.compress_type = 3, zipfile.ZIP_DEFLATED
            mode = 0o755 if data.startswith((b"#!", b"\x7fELF")) else 0o644
            info.external_attr = (stat.S_IFREG | mode) << 16
            archive.writestr(info, data)

        for path in sorted(ROOT.rglob("*")):
            rel = path.relative_to(ROOT)
            if any(p in excluded for p in rel.parts) or (
                ROOT in output.parents and (path == output or output in path.parents)
            ):
                continue
            if path.is_file() and path != dest and path.suffix != ".pyc":
                add(path, rel.as_posix())
        # ZIP 内附同一次构建的安装包，解压后也可完全离线重建。
        add(install, "dist/easytier.tar.gz")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output", type=Path, default=ROOT / "dist", help="输出目录，默认 dist/"
    )
    parser.add_argument(
        "--fetch", action="store_true", help="从官方地址补充缺失的固定版本文件"
    )
    parser.add_argument(
        "--verify-only", action="store_true", help="仅检查输入，不生成安装包"
    )
    parser.add_argument("--no-source", action="store_true", help="只生成安装包")
    args = parser.parse_args()
    manifest = json.loads((ROOT / "vendor/manifest.json").read_text(encoding="utf-8"))
    if args.fetch:
        fetch_vendor(manifest)
    verify(manifest)
    version = (PACKAGE / "version").read_text().strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError("插件 version 须为 x.y.z")
    files = entries()
    if args.verify_only:
        print(
            f'输入校验通过：{len(files)} 个安装文件，ARM64 静态核心 {manifest["version"]}'
        )
        return
    output = args.output.resolve()
    if output == ROOT or output == PACKAGE or PACKAGE in output.parents:
        raise ValueError("输出目录不能覆盖源码或插件目录")
    output.mkdir(parents=True, exist_ok=True)
    epoch = int(os.environ.get("SOURCE_DATE_EPOCH", EPOCH))
    install = output / "easytier.tar.gz"
    pack_install(install, files, epoch)
    artifacts = [install]
    if not args.no_source:
        source = output / "rogsoft_easytier.zip"
        pack_source(source, install, epoch, output)
        artifacts.append(source)
    (output / "md5sumS").write_text(
        "".join(
            f"{hashlib.md5(p.read_bytes()).hexdigest()}  {p.name}\n" for p in artifacts
        )
    )
    (output / "config.json.js").write_text(
        json.dumps(
            {
                "name": "easytier",
                "title": "EasyTier",
                "version": version,
                "core_version": manifest["version"],
                "description": "EasyTier 异地组网与子网代理",
                "home_url": "Module_easytier.asp",
                "platform": "hnd",
                "md5": hashlib.md5(install.read_bytes()).hexdigest(),
                "sha256": sha(install.read_bytes()),
            },
            ensure_ascii=False,
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    for path in artifacts:
        print(f"已生成 {path} ({path.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()
