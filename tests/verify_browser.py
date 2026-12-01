#!/usr/bin/env python3
"""Chromium 页面测试；所有网络请求均由本地固定数据响应。"""

import base64
import json
import os
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
JQUERY = Path(os.environ.get("JQUERY_JS", "/usr/share/javascript/jquery/jquery.min.js"))
CHROME = os.environ.get("CHROME", "/usr/bin/google-chrome")
shots = ROOT / "docs/screenshots"
shots.mkdir(exist_ok=True)


def b64(text):
    return base64.b64encode(text.encode()).decode()


fixture = {
    "easytier_enable": "0",
    "easytier_network": "private-example",
    "easytier_hostname": "RT-AX86U",
    "easytier_dhcp": "1",
    "easytier_ipv4": "10.144.144.1/24",
    "easytier_peers": "",
    "easytier_port": "11010",
    "easytier_mtu": "1380",
    "easytier_proxy_cidrs": "",
    "easytier_open_port": "0",
    "easytier_allow_router": "0",
    "easytier_lan_access": "0",
    "easytier_state": "stopped",
    "easytier_secret_set": "0",
    "easytier_last_error": "",
    "easytier_status_b64": b64("服务尚未运行。"),
    "easytier_log_b64": b64("【浏览器测试数据】插件已安装。"),
}
requests = []


def route_request(route):
    url = route.request.url.split("?")[0]
    if "/_api/" in url:
        if route.request.method == "POST":
            request = json.loads(route.request.post_data)
            requests.append(request)
            action = request["params"][0]
            if action == "apply":
                raw = base64.b64decode(
                    request["fields"]["easytier_request_" + str(request["id"])]
                ).decode()
                values = dict(line.split("=", 1) for line in raw.splitlines())
                for key, value in values.items():
                    if key != "secret_b64":
                        fixture["easytier_" + key] = value
                if values["secret_b64"]:
                    fixture["easytier_secret_set"] = "1"
                fixture["easytier_state"] = (
                    "running" if values["enable"] == "1" else "stopped"
                )
                fixture["easytier_status_b64"] = b64(
                    "【浏览器测试数据】\nVirtual IP: 10.144.144.1/24\nHostname: RT-AX86U\n<script>window.injected=true</script>"
                )
            elif action == "disable":
                fixture["easytier_enable"] = "0"
                fixture["easytier_state"] = "stopped"
            if action != "status":
                fixture["easytier_reply_id"] = str(request["id"])
                fixture["easytier_reply_ok"] = "1"
                fixture["easytier_reply_message"] = ""
            route.fulfill(json={"result": request["id"]})
        else:
            route.fulfill(json={"result": [fixture.copy()]})
    elif url.endswith("/Module_easytier.asp"):
        route.fulfill(
            content_type="text/html",
            body=(ROOT / "easytier/webs/Module_easytier.asp").read_text(),
        )
    elif url.endswith("/js/jquery.js"):
        route.fulfill(content_type="application/javascript", body=JQUERY.read_text())
    elif url.endswith("/state.js"):
        route.fulfill(
            content_type="application/javascript",
            body="""
            window.tabtitle = [[]]; window.tablink = [[]];
            window.show_menu = function (hook) {
                hook();
                document.getElementById('mainMenu').textContent = '软件中心（测试菜单）';
                document.getElementById('tabMenu').textContent = tabtitle[0][1];
            };
        """,
        )
    elif url.endswith("/res/easytier.js"):
        route.fulfill(
            content_type="application/javascript",
            body=(ROOT / "easytier/res/easytier.js").read_text(),
        )
    else:
        route.fulfill(
            content_type=(
                "text/css" if url.endswith(".css") else "application/javascript"
            ),
            body="",
        )


with sync_playwright() as p:
    browser = p.chromium.launch(
        executable_path=CHROME, headless=True, args=["--no-sandbox"], timeout=20000
    )
    try:
        page = browser.new_page(viewport={"width": 1280, "height": 720})
        page.route("**/*", route_request)
        errors = []
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.goto("http://router.test/Module_easytier.asp")
        page.wait_for_function('document.getElementById("dhcp").checked')
        page.wait_for_function('!document.getElementById("et_save").disabled')
        assert page.inner_text("#tabMenu") == "EasyTier"
        assert not page.locator("#ipv4_row").is_visible()
        page.screenshot(path=str(shots / "desktop-dhcp.png"), full_page=True)
        page.check("#enable")
        page.click("#et_save")
        assert "首次启用" in page.inner_text("#et_message")
        assert not any(r["params"] == ["apply"] for r in requests)
        page.fill("#secret", "browser-test-secret")
        page.uncheck("#dhcp")
        assert page.locator("#ipv4_row").is_visible()
        page.fill("#peers", "tcp://node.example.test:11010\nudp://192.0.2.1:11010")
        page.fill("#proxy_cidrs", "192.168.50.0/24")
        page.check("#lan_access")
        page.click("#et_save")
        page.wait_for_function(
            'document.getElementById("et_message").textContent === "配置已保存并应用。"'
        )
        apply = next(r for r in requests if r["params"] == ["apply"])
        assert apply["method"] == "easytier_config.sh"
        raw = base64.b64decode(
            apply["fields"]["easytier_request_" + str(apply["id"])]
        ).decode()
        assert "peers=tcp://node.example.test:11010 udp://192.0.2.1:11010\n" in raw
        assert "secret_b64=" + b64("browser-test-secret") in raw
        assert page.input_value("#secret") == ""
        assert not page.evaluate("window.injected === true")
        assert "<script>" in page.inner_text("#et_status")
        page.fill("#hostname", "unsaved-edit")
        page.click("#et_refresh")
        page.wait_for_function('!document.getElementById("et_refresh").disabled')
        assert page.input_value("#hostname") == "unsaved-edit"
        page.screenshot(path=str(shots / "desktop-manual.png"), full_page=True)
        page.set_viewport_size({"width": 390, "height": 844})
        assert page.evaluate(
            "document.documentElement.scrollWidth <= window.innerWidth"
        )
        page.screenshot(path=str(shots / "mobile.png"), full_page=True)
        page.click("#et_disable")
        page.wait_for_function(
            'document.getElementById("et_message").textContent === "服务已停用。"'
        )
        assert not page.is_checked("#enable")
        assert not errors, errors
        print(
            "Chromium：显隐、首次密码校验、API 提交、密码清理、状态转义、保留未保存输入、停用及窄屏布局通过。"
        )
    finally:
        browser.close()
