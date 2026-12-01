#!/usr/bin/env python3
"""以 QEMU 运行两份正式 ARM64 核心，仅在回环接口建立连接，不创建 TUN。"""

import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
QEMU = os.environ.get("QEMU_AARCH64", shutil.which("qemu-aarch64-static") or "")
if not QEMU:
    raise SystemExit("请设置 QEMU_AARCH64 为 qemu-aarch64-static 的路径。")


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


with tempfile.TemporaryDirectory(prefix="easytier-core-") as tmp:
    folder = Path(tmp)
    port, rpc_a, rpc_b = free_port(), free_port(), free_port()
    processes = []
    try:
        for index, rpc in enumerate((rpc_a, rpc_b)):
            config = folder / f"{index}.toml"
            config.write_text(
                f"""instance_name = "test-{index}"
hostname = "loopback-{index}"
ipv4 = "10.233.45.{index+1}/24"
listeners = ["tcp://127.0.0.1:{port if index == 0 else free_port()}"]
stun_servers = ["127.0.0.1:9"]
stun_servers_v6 = []
[network_identity]
network_name = "local-port-validation"
network_secret = "local-test-secret-123"
"""
                + (f'[[peer]]\nuri = "tcp://127.0.0.1:{port}"\n' if index else "")
                + """[flags]
no_tun = true
enable_ipv6 = false
disable_p2p = true
disable_udp_hole_punching = true
disable_tcp_hole_punching = true
disable_upnp = true
private_mode = true
bind_device = false
"""
            )
            env = dict(
                os.environ,
                XDG_CONFIG_HOME=str(folder / "config"),
                XDG_DATA_HOME=str(folder / "data"),
            )
            processes.append(
                subprocess.Popen(
                    [
                        QEMU,
                        str(ROOT / "easytier/bin/easytier-core"),
                        "-c",
                        str(config),
                        "--disable-env-parsing",
                        "--machine-id",
                        f"local-test-{index}",
                        "--rpc-portal",
                        f"127.0.0.1:{rpc}",
                        "--rpc-portal-whitelist",
                        "127.0.0.1/32",
                        "--console-log-level",
                        "off",
                    ],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    env=env,
                )
            )
        deadline = time.monotonic() + 35
        output = ""
        while time.monotonic() < deadline:
            if any(p.poll() is not None for p in processes):
                raise RuntimeError("ARM64 核心提前退出")
            result = subprocess.run(
                [
                    QEMU,
                    str(ROOT / "easytier/bin/easytier-cli"),
                    "--rpc-portal",
                    f"127.0.0.1:{rpc_b}",
                    "peer",
                ],
                capture_output=True,
                timeout=6,
            )
            output = result.stdout.decode()
            if result.returncode == 0 and "loopback-0" in output:
                print("ARM64 核心：两实例回环 TCP 建链、认证及真实 CLI peer 查询通过。")
                print(output)
                break
            time.sleep(1)
        else:
            raise RuntimeError("未在期限内发现回环对等节点：" + output)
        result = subprocess.run(
            [
                QEMU,
                str(ROOT / "easytier/bin/easytier-cli"),
                "--rpc-portal",
                f"127.0.0.1:{rpc_a}",
                "node",
                "info",
            ],
            capture_output=True,
            timeout=6,
            check=True,
        )
        assert "loopback-0" in result.stdout.decode()
    finally:
        for process in processes:
            process.terminate()
        for process in processes:
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
