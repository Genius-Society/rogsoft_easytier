#!/usr/bin/env python3
"""BusyBox ash 生命周期/输入安全测试；可使用 QEMU 调用真实 ARM64 配置校验器。"""

import base64
import hashlib
import fcntl
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import tarfile
import tempfile
import tomllib
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BUSYBOX = shutil.which("busybox")
QEMU = os.environ.get("QEMU_AARCH64", shutil.which("qemu-aarch64-static") or "")


class RouterTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="easytier-test-")
        self.path = Path(self.tmp.name)
        self.router = self.path / "koolshare"
        shutil.copytree(ROOT / "easytier", self.router)
        self.run_dir = self.path / "run"
        self.mock = self.path / "mock"
        self.mock.mkdir()
        for name in ("dbus", "nvram", "cru", "ip", "iptables", "uname"):
            shutil.copy(ROOT / "tests/router_mock.py", self.mock / name)
            (self.mock / name).chmod(0o755)
        # 某些 BusyBox ash 优先执行内置 ip/uname applet，使用函数确保替身隔离。
        commands = ("dbus", "nvram", "cru", "ip", "iptables", "uname")
        (self.router / "scripts/base.sh").write_text(
            "http_response() { :; }\n"
            + "".join(
                f'{name}() {{ "{self.mock / name}" "$@"; }}\n' for name in commands
            )
        )
        self.env = dict(
            os.environ,
            ET_ROOT=str(self.router),
            ET_RUN=str(self.run_dir),
            ET_TUN="/dev/null",
            MOCK_STATE=str(self.path),
            PATH=str(self.mock) + ":" + os.environ["PATH"],
        )
        core = self.router / "bin/easytier-core"
        # 网络进程用替身；配置校验优先运行真实的 ARM64 核心。
        if QEMU:
            check = f'exec "{QEMU}" "{ROOT / "easytier/bin/easytier-core"}" "$@"'
        else:
            check = "exit 0"
        core.write_text(
            '#!/bin/sh\ncase " $* " in *" --version "*) echo easytier-core-2.6.4; exit 0 ;; *" --check-config "*) '
            + check
            + " ;; esac\n"
            'trap "exit 0" TERM INT\nwhile :; do sleep 1; done\n'
        )
        core.chmod(0o755)
        cli = self.router / "bin/easytier-cli"
        cli.write_text(
            '#!/bin/sh\nprintf "Virtual IP: 10.144.144.1/24\\nHostname: RT-AX86U\\n"\n'
        )
        cli.chmod(0o755)
        self.call_lib("prepare; defaults")

    def tearDown(self):
        self.control("disable", check=False)
        self.tmp.cleanup()

    def call_lib(self, code):
        subprocess.run(
            [BUSYBOX, "ash", "-c", '. "$ET_ROOT/scripts/easytier_lib.sh"; ' + code],
            env=self.env,
            check=True,
        )

    def db(self):
        return json.loads((self.path / "dbus.json").read_text())

    def set_db(self, key, value):
        subprocess.run(
            [str(self.mock / "dbus"), "set", key + "=" + value],
            env=self.env,
            check=True,
        )

    def control(self, action, check=True, extra=None):
        return subprocess.run(
            [BUSYBOX, "ash", str(self.router / "scripts/easytier_config.sh"), action],
            env=dict(self.env, **(extra or {})),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=35,
            check=check,
        )

    def request(self, **changes):
        values = dict(
            enable="1",
            network="private-test",
            hostname="RT-AX86U",
            dhcp="0",
            ipv4="10.144.144.1/24",
            peers="tcp://example.test:11010 udp://192.0.2.1:11010",
            port="11010",
            mtu="1380",
            proxy_cidrs="192.168.50.0/24",
            open_port="1",
            allow_router="0",
            lan_access="1",
            secret_b64=base64.b64encode(b"test-secret-123").decode(),
        )
        values.update(changes)
        text = "".join(f"{k}={v}\n" for k, v in values.items())
        self.set_db("easytier_request", base64.b64encode(text.encode()).decode())

    def test_full_lifecycle_and_firewall(self):
        self.request()
        self.control("apply")
        self.assertEqual(self.db()["easytier_state"], "running")
        pid = int((self.run_dir / "core.pid").read_text())
        self.assertNotIn("easytier_request", self.db())
        self.assertNotIn("test-secret", json.dumps(self.db()))
        conf = tomllib.loads((self.router / "configs/easytier/config.toml").read_text())
        self.assertEqual(conf["proxy_network"][0]["cidr"], "192.168.50.0/24")
        self.assertEqual(conf["flags"]["dev_name"], "etks0")
        self.assertTrue(conf["flags"]["private_mode"])
        self.assertEqual(
            (self.router / "configs/easytier/secret").stat().st_mode & 0o777, 0o600
        )
        self.control("firewall")
        self.control("firewall")
        fw = json.loads((self.path / "firewall.json").read_text())
        self.assertEqual(fw['filter:INPUT'].count(['-j', 'ETKS_IN']), 1)
        # 15888 回环放行 + 15888 丢弃 + 端口 TCP/UDP 放行 + 已建连接回包 + 默认丢弃。
        self.assertEqual(len(fw['filter:ETKS_IN']), 6)
        self.assertIn("nat:ETKS_NAT", fw)
        self.assertIn(
            "easytier_watchdog", json.loads((self.path / "cron.json").read_text())
        )
        os.kill(pid, signal.SIGKILL)
        self.control("watchdog")
        self.assertNotEqual(pid, int((self.run_dir / "core.pid").read_text()))
        self.control("disable")
        self.control("watchdog")
        self.assertEqual(self.db()["easytier_state"], "stopped")
        self.assertFalse((self.run_dir / "core.pid").exists())
        self.assertNotIn(
            "filter:ETKS_IN", json.loads((self.path / "firewall.json").read_text())
        )
        self.assertEqual(json.loads((self.path / "cron.json").read_text()), {})

    def test_invalid_input_keeps_service_and_secret(self):
        self.request()
        self.control("apply")
        original = (self.router / "configs/easytier/config.toml").read_bytes()
        pid = (self.run_dir / "core.pid").read_text()
        for changes in [
            dict(network="$(touch /tmp/et-injected)"),
            dict(port="15888"),
            dict(port="011010"),
            dict(ipv4="999.1.1.1/24"),
            dict(proxy_cidrs="192.168.50.1/24"),
            dict(peers="tcp://example.test:0"),
            dict(peers='udp://x:11010"'),
            dict(secret_b64=base64.b64encode(b"abc\n12345678").decode()),
            dict(secret_b64=base64.b64encode(b"abc\x0012345678").decode()),
        ]:
            self.request(**changes)
            self.assertNotEqual(
                self.control("apply", check=False).returncode, 0, changes
            )
            self.assertEqual(
                (self.router / "configs/easytier/config.toml").read_bytes(), original
            )
            self.assertEqual((self.run_dir / "core.pid").read_text(), pid)
            self.assertNotIn("easytier_request", self.db())
        self.assertFalse(Path("/tmp/et-injected").exists())

    def test_password_escape_dhcp_and_retention(self):
        password = 'p"\\${HOME}$(id)`echo x`'
        self.request(dhcp="1", secret_b64=base64.b64encode(password.encode()).decode())
        self.control("apply")
        conf = tomllib.loads((self.router / "configs/easytier/config.toml").read_text())
        self.assertEqual(conf["network_identity"]["network_secret"], password)
        self.assertTrue(conf["dhcp"])
        self.assertNotIn("ipv4", conf)
        self.request(secret_b64="")
        self.control("apply")
        self.assertEqual(
            (self.router / "configs/easytier/secret").read_text(), password
        )

    def test_failure_closes_firewall_and_does_not_kill_foreign_pid(self):
        self.request()
        result = self.control("apply", check=False, extra={"MOCK_FAIL_FW": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.db()["easytier_state"], "error")
        self.assertFalse((self.run_dir / "core.pid").exists())
        (self.run_dir / "core.pid").write_text(str(os.getpid()))
        self.control("disable")
        os.kill(os.getpid(), 0)

    def test_installer_upgrade_and_uninstall_preserve_other_plugins(self):
        self.request()
        self.control("apply")
        config = (self.router / "configs/easytier/config.toml").read_bytes()
        stage = self.path / "package"
        shutil.copytree(ROOT / "easytier", stage)
        for name in ("easytier-core", "easytier-cli"):
            shutil.copy(self.router / "bin" / name, stage / "bin" / name)
        # 本测试模拟安装器，使用替身二进制；正式包单独核验官方二进制。
        sums = "".join(
            f"{hashlib.md5(p.read_bytes()).hexdigest()}  {p.relative_to(stage).as_posix()}\n"
            for p in sorted(stage.rglob("*"))
            if p.is_file()
        )
        (stage / "md5sumS").write_text(sums)
        marker = self.router / "res/another-plugin.txt"
        marker.write_text("preserve")
        result = subprocess.run(
            [BUSYBOX, "ash", str(stage / "install.sh")],
            env=self.env,
            capture_output=True,
            timeout=35,
        )
        self.assertEqual(
            result.returncode, 0, result.stderr.decode() + result.stdout.decode()
        )
        self.assertEqual(
            config, (self.router / "configs/easytier/config.toml").read_bytes()
        )
        self.assertEqual(self.db()["softcenter_module_easytier_install"], "1")
        self.assertEqual(self.db()["easytier_state"], "running")
        # 固件不支持 iptables -w 且旧防火墙链已不存在时，旧安装库清理会返回非零；
        # 覆盖安装不得因此中止，且服务须用新文件重新启动。
        (self.path / "firewall.json").write_text(
            json.dumps(
                {"filter:INPUT": [], "filter:FORWARD": [], "nat:POSTROUTING": []}
            )
        )
        result = subprocess.run(
            [BUSYBOX, "ash", str(stage / "install.sh")],
            env=dict(self.env, MOCK_NO_W="1"),
            capture_output=True,
            timeout=35,
        )
        self.assertEqual(
            result.returncode, 0, result.stderr.decode() + result.stdout.decode()
        )
        self.assertEqual(self.db()["easytier_state"], "running")
        # 注入替换失败，确认还原文件、保留配置并恢复旧服务。
        shutil.copy(ROOT / "tests/router_mock.py", self.mock / "mv")
        (self.mock / "mv").chmod(0o755)
        with (self.router / "scripts/base.sh").open("a") as base:
            base.write(f'mv() {{ "{self.mock / "mv"}" "$@"; }}\n')
        result = subprocess.run(
            [BUSYBOX, "ash", str(stage / "install.sh")],
            env=dict(self.env, MOCK_FAIL_INSTALL="1"),
            capture_output=True,
            timeout=35,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("已还原", result.stdout.decode())
        self.assertEqual(
            config, (self.router / "configs/easytier/config.toml").read_bytes()
        )
        self.assertEqual(self.db()["easytier_state"], "running")
        # 再次安装也须成功，验证后台进程没有继承安装锁。
        result = subprocess.run(
            [BUSYBOX, "ash", str(stage / "install.sh")],
            env=self.env,
            capture_output=True,
            timeout=35,
        )
        self.assertEqual(
            result.returncode, 0, result.stderr.decode() + result.stdout.decode()
        )
        result = subprocess.run(
            [BUSYBOX, "ash", str(self.router / "scripts/uninstall_easytier.sh")],
            env=self.env,
            capture_output=True,
            timeout=35,
        )
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(marker.read_text(), "preserve")
        self.assertFalse((self.router / "configs/easytier").exists())
        self.assertFalse((self.router / "bin/easytier-core").exists())
        self.assertNotIn("softcenter_module_easytier_install", self.db())

    def test_http_request_isolation_and_busy_reply(self):
        self.request(enable="0")
        encoded = self.db()["easytier_request"]
        self.set_db("easytier_request_123", encoded)
        subprocess.run(
            [str(self.mock / "dbus"), "remove", "easytier_request"],
            env=self.env,
            check=True,
        )
        command = [BUSYBOX, "ash", str(self.router / "scripts/easytier_config.sh")]
        result = subprocess.run(
            command + ["123", "apply"], env=self.env, capture_output=True, timeout=15
        )
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(self.db()["easytier_reply_id"], "123")
        self.assertEqual(self.db()["easytier_reply_ok"], "1")
        self.assertNotIn("easytier_request_123", self.db())
        self.set_db("easytier_request_456", encoded)
        with (self.run_dir / "service.lock").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            result = subprocess.run(
                command + ["456", "apply"], env=self.env, capture_output=True, timeout=5
            )
        self.assertEqual(result.returncode, 1)
        self.assertNotIn("easytier_request_456", self.db())
        self.assertEqual(self.db()["easytier_reply_id"], "456")
        self.assertEqual(self.db()["easytier_reply_ok"], "0")


class BuildTest(unittest.TestCase):
    def test_archives_and_reproducibility(self):
        with tempfile.TemporaryDirectory(prefix="easytier-build-") as tmp:
            out = Path(tmp) / "out"
            subprocess.run(
                ["python3", str(ROOT / "build.py"), "--output", str(out)], check=True
            )
            install, source = out / "easytier.tar.gz", out / "rogsoft_easytier.zip"
            first = hashlib.sha256(install.read_bytes()).hexdigest()
            with tarfile.open(install) as tar:
                self.assertTrue(
                    all(
                        p.name.startswith("easytier") and ".." not in Path(p.name).parts
                        for p in tar
                    )
                )
                self.assertEqual(tar.getmember("easytier/install.sh").mode, 0o755)
                self.assertEqual(
                    tar.extractfile("easytier/.valid").read().strip(), b"hnd"
                )
                self.assertEqual(
                    tar.extractfile("easytier/bin/easytier-core").read()[:5],
                    b"\x7fELF\x02",
                )
            with zipfile.ZipFile(source) as archive:
                self.assertIn(
                    "rogsoft_easytier/vendor/EasyTier-v2.6.4-source.tar.gz",
                    archive.namelist(),
                )
                self.assertEqual(
                    archive.read("rogsoft_easytier/dist/easytier.tar.gz"),
                    install.read_bytes(),
                )
                archive.extractall(Path(tmp) / "unzip")
            # ZIP 解压后的权限可能丢失，构建器仍须恢复安装包中的执行权限。
            subprocess.run(
                [
                    "python3",
                    str(Path(tmp) / "unzip/rogsoft_easytier/build.py"),
                    "--output",
                    str(Path(tmp) / "rebuilt"),
                    "--no-source",
                ],
                check=True,
            )
            self.assertEqual(
                first,
                hashlib.sha256(
                    (Path(tmp) / "rebuilt/easytier.tar.gz").read_bytes()
                ).hexdigest(),
            )


if __name__ == "__main__":
    unittest.main(verbosity=2)
