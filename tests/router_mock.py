#!/usr/bin/env python3
"""测试替身：模拟 dbus、cru、nvram 与 iptables，不修改宿主网络。"""

import json
import os
from pathlib import Path
import sys

ROOT = Path(os.environ["MOCK_STATE"])
name, args = Path(sys.argv[0]).name, sys.argv[1:]


def read(file, default):
    p = ROOT / file
    return json.loads(p.read_text()) if p.exists() else default


def write(file, data):
    (ROOT / file).write_text(json.dumps(data))


if name == "dbus":
    data = read("dbus.json", {})
    if args[0] == "get":
        print(data.get(args[1], ""))
    elif args[0] == "set":
        key, value = args[1].split("=", 1)
        data[key] = value
        write("dbus.json", data)
    elif args[0] == "remove":
        data.pop(args[1], None)
        write("dbus.json", data)
    elif args[0] == "list":
        print("\n".join(f"{k}={v}" for k, v in data.items() if k.startswith(args[1])))
elif name == "nvram":
    print({"lan_ifname": "br0", "productid": "RT-AX86U"}.get(args[1], ""))
elif name == "ip":
    print("192.168.50.0/24 proto kernel scope link src 192.168.50.1")
elif name == "cru":
    data = read("cron.json", {})
    if args[0] == "d":
        data.pop(args[1], None)
    else:
        data[args[1]] = args[2]
    write("cron.json", data)
elif name == "uname":
    print("aarch64" if "-m" in args else "4.1.52")
elif name == "mv":
    source, dest = args[-2:]
    if (
        os.environ.get("MOCK_FAIL_INSTALL")
        and "/new/bin/easytier-cli" in source
        and not (ROOT / "failed-move").exists()
    ):
        (ROOT / "failed-move").touch()
        sys.exit(1)
    os.replace(source, dest)
elif name == "iptables":
    if os.environ.get("MOCK_NO_W") and "-w" in args:
        sys.exit(1)
    data = read(
        "firewall.json",
        {"filter:INPUT": [], "filter:FORWARD": [], "nat:POSTROUTING": []},
    )
    if "-w" in args:
        args.remove("-w")
    table = "filter"
    if "-t" in args:
        i = args.index("-t")
        table = args[i + 1]
        del args[i : i + 2]
    op, chain = args[:2]
    key, rule = table + ":" + chain, args[2:]
    if os.environ.get("MOCK_FAIL_FW") and op == "-A":
        sys.exit(1)
    if op == "-N":
        if key in data:
            sys.exit(1)
        data[key] = []
    elif op == "-A":
        data[key].append(rule)
    elif op == "-I":
        data[key].insert(0, rule[1:] if rule and rule[0].isdigit() else rule)
    elif op == "-D":
        if key not in data or rule not in data[key]:
            sys.exit(1)
        data[key].remove(rule)
    elif op == "-F":
        if key not in data:
            sys.exit(1)
        data[key] = []
    elif op == "-X":
        if key not in data:
            sys.exit(1)
        del data[key]
    write("firewall.json", data)
else:
    raise SystemExit("未知测试命令：" + name)
