<!DOCTYPE html>
<html lang="zh-CN">

<head>
    <meta charset="utf-8">
    <meta http-equiv="X-UA-Compatible" content="IE=edge">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta http-equiv="Cache-Control" content="no-store">
    <title>软件中心 - EasyTier</title>
    <link rel="stylesheet" href="/index_style.css">
    <link rel="stylesheet" href="/form_style.css">
    <link rel="stylesheet" href="/res/softcenter.css">
    <script src="/js/jquery.js"></script>
    <script src="/state.js"></script>
    <script src="/general.js"></script>
    <script src="/popup.js"></script>
    <script src="/help.js"></script>
    <script src="/res/softcenter.js"></script>
    <style>
        body {
            background: #263238;
            color: #edf2f5;
            font: 14px/1.6 Arial, "Microsoft Yahei", sans-serif;
            margin: 0
        }

        #et_layout {
            width: 1000px;
            margin: 24px auto;
            display: flex;
            align-items: flex-start;
            gap: 16px
        }

        #et_menu {
            width: 190px;
            flex: none
        }

        #et_main {
            width: 780px;
            min-width: 0
        }

        #tabMenu {
            max-width: 100%
        }

        #et_content {
            width: 100%;
            box-sizing: border-box;
            background: #303e44;
            border: 1px solid #64757c;
            border-radius: 8px;
            padding: 24px
        }

        #et_content h1 {
            font-size: 26px;
            margin: 0
        }

        #et_content h2 {
            font-size: 18px;
            margin: 24px 0 10px
        }

        .et_heading {
            display: flex;
            align-items: center;
            gap: 12px
        }

        #return_btn {
            cursor: pointer;
            margin-left: auto;
            flex: none
        }

        .et_hint {
            color: #bdccd3;
            font-size: 13px;
            margin: 6px 0 12px
        }

        .et_row {
            display: grid;
            grid-template-columns: 180px minmax(0, 1fr);
            gap: 14px;
            padding: 12px 0;
            border-bottom: 1px solid #46565d;
            align-items: start
        }

        .et_row>label {
            padding-top: 6px
        }

        #et_content input[type=text],
        #et_content input[type=password],
        #et_content input[type=number],
        #et_content textarea {
            background: #1e2a30;
            color: #fff;
            border: 1px solid #82949d;
            border-radius: 4px;
            padding: 8px;
            font: 14px/1.4 monospace;
            box-sizing: border-box;
            width: 100%;
            max-width: 100%
        }

        #et_content input[type=checkbox] {
            width: 17px;
            height: 17px;
            vertical-align: middle;
            margin: 0 6px 0 0
        }

        #et_content textarea {
            resize: vertical;
            min-height: 84px
        }

        #et_content button {
            background: #526871;
            color: #fff;
            border: 1px solid #90a4ae;
            border-radius: 5px;
            padding: 9px 16px;
            cursor: pointer;
            font-size: 14px
        }

        #et_content button.primary {
            background: #126a90;
            border-color: #65b7d9
        }

        #et_content button:disabled {
            opacity: .5;
            cursor: wait
        }

        #et_content input:focus,
        #et_content textarea:focus,
        #et_content button:focus {
            outline: 2px solid #76d4ff;
            outline-offset: 2px
        }

        .et_actions {
            display: flex;
            gap: 12px;
            align-items: center;
            flex-wrap: wrap;
            margin-top: 22px
        }

        #et_message {
            white-space: pre-wrap;
            color: #ffcc9e;
            margin: 12px 0
        }

        #et_state {
            border: 1px solid #93a4ad;
            border-radius: 20px;
            padding: 3px 12px;
            white-space: nowrap
        }

        #et_state[data-state=running] {
            color: #a5e2bc;
            border-color: #7bc899
        }

        #et_state[data-state=error] {
            color: #ffbb98;
            border-color: #df9672
        }

        #et_status,
        #et_log {
            background: #1c282e;
            color: #d8e7ee;
            white-space: pre-wrap;
            overflow-wrap: anywhere;
            max-height: 340px;
            overflow: auto;
            padding: 14px;
            border: 1px solid #64757c;
            border-radius: 4px;
            font: 12px/1.6 monospace
        }

        #et_content a {
            color: #8bd6fa
        }

        #et_content details {
            margin-top: 20px
        }

        #et_content summary {
            cursor: pointer
        }

        #et_content [hidden] {
            display: none !important
        }

        @media(max-width:1050px) {
            #et_layout {
                width: auto;
                margin: 16px
            }

            #et_menu {
                width: 170px
            }

            #et_main {
                flex: 1;
                min-width: 0
            }
        }

        @media(max-width:720px) {
            #et_menu {
                display: none
            }

            #et_content {
                padding: 16px
            }

            .et_row {
                grid-template-columns: 1fr;
                gap: 4px
            }

            .et_heading {
                align-items: flex-start;
                flex-direction: column
            }
        }
    </style>
    <script src="/res/easytier.js"></script>
</head>

<body id="app" skin="ASUSWRT">
    <div id="TopBanner"></div>
    <div id="Loading" class="popup_bg"></div>
    <div id="et_layout">
        <aside id="et_menu">
            <div id="mainMenu"></div>
            <div id="subMenu"></div>
        </aside>
        <div id="et_main">
            <div id="tabMenu" class="submenuBlock"></div>
            <main id="et_content">
                <div class="et_heading">
                    <h1>EasyTier 异地组网</h1><span id="et_state" role="status">正在读取</span><img id="return_btn"
                        alt="返回软件中心" title="返回软件中心" src="/images/backprev.png" onclick="reload_Soft_Center();"
                        onmouseover="this.src='/images/backprevclick.png'" onmouseout="this.src='/images/backprev.png'">
                </div>
                <p class="et_hint">RT-AX86U · Koolshare HND · <span id="et_version">插件 1.0.0 / 核心 2.6.4</span></p>
                <p>同一虚拟网络使用相同的网络名与密码。连接节点可填写自建入口或受信任的共享节点；无需中心控制器。</p>
                <div id="et_message" role="alert" aria-live="polite"></div>
                <form id="et_form" autocomplete="off">
                    <div class="et_row"><label for="enable">服务开关</label>
                        <div><label><input id="enable" type="checkbox">启用 EasyTier，并在开机后恢复</label></div>
                    </div>
                    <h2>网络身份</h2>
                    <div class="et_row"><label for="network">网络名</label>
                        <div><input id="network" type="text" maxlength="64" spellcheck="false" required>
                            <p class="et_hint">1–64 个英文、数字、点、下划线或连字符，建议使用独特名称。</p>
                        </div>
                    </div>
                    <div class="et_row"><label for="secret">网络密码</label>
                        <div><input id="secret" type="password" maxlength="128" autocomplete="new-password">
                            <p id="secret_hint" class="et_hint">首次启用须设置密码。8–128 个可打印 ASCII 字符。</p>
                        </div>
                    </div>
                    <div class="et_row"><label for="hostname">节点名称</label>
                        <div><input id="hostname" type="text" maxlength="32" spellcheck="false" required></div>
                    </div>
                    <h2>连接设置</h2>
                    <div class="et_row"><label for="dhcp">虚拟 IPv4</label>
                        <div><label><input id="dhcp" type="checkbox">自动分配（EasyTier DHCP）</label>
                            <p class="et_hint">固定地址模式下，各节点须使用同一虚拟网段中的不同地址。</p>
                        </div>
                    </div>
                    <div class="et_row" id="ipv4_row"><label for="ipv4">固定虚拟地址</label>
                        <div><input id="ipv4" type="text" placeholder="10.144.144.1/24" spellcheck="false"></div>
                    </div>
                    <div class="et_row"><label for="peers">连接节点</label>
                        <div><textarea id="peers" rows="3" spellcheck="false"
                                placeholder="tcp://入口域名:11010&#10;udp://公网IPv4:11010"></textarea>
                            <p class="et_hint">每行一个 TCP 或 UDP 地址，最多 16 个。留空时作为等待连接的入口节点。无公网地址时，须填写可达的其他节点。</p>
                        </div>
                    </div>
                    <div class="et_row"><label for="port">本机监听端口</label>
                        <div><input id="port" type="number" min="1024" max="65535" required><label><input id="open_port"
                                    type="checkbox">在路由器防火墙放行该 TCP / UDP 端口</label>
                            <p class="et_hint">默认不放行。接受公网主动连接时需启用；上级 NAT 仍需单独转发端口。管理 RPC 15888 仅绑定本机。</p>
                        </div>
                    </div>
                    <div class="et_row"><label for="mtu">虚拟网卡 MTU</label>
                        <div><input id="mtu" type="number" min="576" max="1500" required></div>
                    </div>
                    <h2>子网访问</h2>
                    <div class="et_row"><label for="proxy_cidrs">发布本地子网</label>
                        <div><textarea id="proxy_cidrs" rows="2" spellcheck="false"
                                placeholder="192.168.50.0/24"></textarea>
                            <p class="et_hint">每行一个网络 CIDR。通过 EasyTier 用户态代理，让同网节点访问这些本地子网。留空则不发布；各站点 LAN 网段应避免重叠。</p>
                        </div>
                    </div>
                    <div class="et_row"><label for="lan_access">LAN 主动访问远端</label>
                        <div><label><input id="lan_access" type="checkbox">允许主 LAN 网桥设备经 EasyTier 访问远端网络</label>
                            <p class="et_hint">使用 etks0 上的 NAT；远端须发布目标子网。LAN 设备须以本路由器为网关。仅适用于主 LAN，不包含访客网络。</p>
                        </div>
                    </div>
                    <div class="et_row"><label for="allow_router">虚拟网络访问路由器</label>
                        <div><label><input id="allow_router" type="checkbox">允许虚拟网卡上的节点访问路由器本机服务</label>
                            <p class="et_hint">默认关闭。开启后包含本机管理服务；已发布子网的用户态代理也可访问该子网内的地址。</p>
                        </div>
                    </div>
                    <div class="et_actions"><button class="primary" id="et_save" type="submit">保存并应用</button><button
                            id="et_disable" type="button">立即停用</button><span class="et_hint">先校验配置，再更新服务。</span></div>
                </form>
                <h2>运行状态</h2>
                <p class="et_hint">“进程运行中”表示核心存活；是否联网以节点、虚拟 IP 和路由结果为准。状态约每 15 秒刷新。</p>
                <button type="button" id="et_refresh">刷新状态</button>
                <pre id="et_status" tabindex="0">尚无状态</pre>
                <details>
                    <summary>服务操作日志</summary>
                    <pre id="et_log" tabindex="0">尚无日志</pre>
                </details>
                <details>
                    <summary>使用说明与范围</summary>
                    <p>此版本提供一个虚拟网络实例，使用 IPv4 TUN 网卡 etks0；支持 TCP / UDP 节点入口、P2P 和中继。关闭自动 UPnP，不提供公共共享中继服务。公网 IPv6、Web
                        管理、WireGuard 门户和任意命令行参数不在本页面范围内。</p>
                    <p>配置与密码保存在 JFFS，运行日志在内存中并限制大小。升级保留配置，卸载清除配置。网络密码留空时保留原密码。</p>
                    <p><a href="https://easytier.cn/" target="_blank" rel="noopener noreferrer">EasyTier 官方文档</a> · <a
                            href="https://github.com/EasyTier/EasyTier/releases/tag/v2.6.4" target="_blank"
                            rel="noopener noreferrer">核心版本与源码</a> · 本插件尚需 RT-AX86U 实机验收。</p>
                </details>
            </main>
        </div>
    </div>
    <div id="footer"></div>
</body>

</html>