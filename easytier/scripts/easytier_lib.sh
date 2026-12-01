#!/bin/sh
# 仅由控制器加载；不执行 dbus export，不把网页输入当作 Shell 代码。
ET_ROOT=${ET_ROOT:-/koolshare}
ET_RUN=${ET_RUN:-/tmp/easytier}
ET_TUN=${ET_TUN:-/dev/net/tun}
ET_CONF="$ET_ROOT/configs/easytier"
ET_CORE="$ET_ROOT/bin/easytier-core"
ET_CLI="$ET_ROOT/bin/easytier-cli"
ET_REQUEST_KEY=${ET_REQUEST_KEY:-easytier_request}
ET_KEYS="enable network hostname dhcp ipv4 peers port mtu proxy_cidrs open_port allow_router lan_access"

prepare() {
    umask 077
    mkdir -p "$ET_CONF" "$ET_RUN" "$ET_RUN/logs" || return 1
    chmod 700 "$ET_CONF" "$ET_RUN" "$ET_RUN/logs"
}
get() { dbus get "easytier_$1"; }
put() { dbus set "easytier_$1=$2"; }
log() {
    [ ! -f "$ET_RUN/control.log" ] || [ "$(wc -c < "$ET_RUN/control.log")" -lt 65536 ] ||
        mv -f "$ET_RUN/control.log" "$ET_RUN/control.log.1"
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$ET_RUN/control.log"
}
fail() { put last_error "$*"; log "$*"; return 1; }
default() { [ -n "$(get "$1")" ] || put "$1" "$2"; }
defaults() {
    default enable 0; default network easytier-private; default hostname RT-AX86U
    default dhcp 1; default ipv4 10.144.144.1/24; default port 11010; default mtu 1380
    default open_port 0; default allow_router 0; default lan_access 0
}
load_values() {
    enable=$(get enable); network=$(get network); hostname=$(get hostname)
    dhcp=$(get dhcp); ipv4=$(get ipv4); peers=$(get peers); port=$(get port); mtu=$(get mtu)
    proxy_cidrs=$(get proxy_cidrs); open_port=$(get open_port)
    allow_router=$(get allow_router); lan_access=$(get lan_access)
}
number() {
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    [ "${#1}" -le 5 ] && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ] &&
        { [ "$1" = 0 ] || [ "${1#0}" = "$1" ]; }
}
cidr() {
    printf '%s\n' "$1" | awk -F/ -v network_only="${2:-0}" '
    NF != 2 || $2 !~ /^[0-9]+$/ || $2 < 1 || $2 > 32 {exit 1}
    {n=split($1,a,"."); if(n!=4) exit 1; v=0;
     for(i=1;i<=4;i++){if(a[i]!~/^[0-9]+$/ || a[i]>255 || (length(a[i])>1 && substr(a[i],1,1)=="0")) exit 1; v=v*256+a[i]}
     if(a[1]==0 || a[1]==127 || a[1]>=224) exit 1;
     block=1; for(j=$2;j<32;j++) block*=2;
     if(network_only && v % block != 0) exit 1;}'
}
lan_info() {
    lan_if=$(nvram get lan_ifname)
    case "$lan_if" in ''|*[!A-Za-z0-9_.:-]*) return 1 ;; esac
    lan_cidr=$(ip -4 route show dev "$lan_if" scope link 2>/dev/null | awk '$1 ~ /^[0-9]+\./ && $1 ~ /\// {print $1; exit}')
    cidr "$lan_cidr" 1
}
validate() {
    for flag in "$enable" "$dhcp" "$open_port" "$allow_router" "$lan_access"; do
        case "$flag" in 0|1) ;; *) fail '开关值必须为 0 或 1。'; return 1 ;; esac
    done
    case "$network" in ''|*[!A-Za-z0-9_.-]*) fail '网络名仅允许英文、数字、点、下划线和连字符。'; return 1 ;; esac
    case "$hostname" in ''|*[!A-Za-z0-9_.-]*) fail '节点名称格式无效。'; return 1 ;; esac
    [ "${#network}" -le 64 ] && [ "${#hostname}" -le 32 ] || { fail '网络名或节点名称过长。'; return 1; }
    number "$port" 1024 65535 && [ "$port" != 15888 ] || { fail '监听端口须为 1024–65535，且不能使用 15888。'; return 1; }
    number "$mtu" 576 1500 || { fail 'MTU 须为 576–1500。'; return 1; }
    [ "$dhcp" = 1 ] || cidr "$ipv4" || { fail '虚拟 IPv4 须为有效地址/前缀，例如 10.144.144.1/24。'; return 1; }
    [ "${#peers}" -le 2048 ] && [ "${#proxy_cidrs}" -le 512 ] || { fail '节点或子网列表过长。'; return 1; }
    peer_count=0
    for peer in $peers; do
        peer_count=$((peer_count + 1))
        # 限定明确端口的 IPv4/域名 TCP、UDP 节点，拒绝凭据、引号、Shell 与 TOML 元字符。
        printf '%s\n' "$peer" | awk '
        !/^(tcp|udp):\/\/[A-Za-z0-9][A-Za-z0-9.-]*:[0-9]+$/ {exit 1}
        {n=split($0,a,":"); if(a[n]<1 || a[n]>65535) exit 1}' || { fail '节点须为 tcp://域名或IPv4:端口 或 udp://域名或IPv4:端口。'; return 1; }
    done
    [ "$peer_count" -le 16 ] || { fail '最多配置 16 个直连节点。'; return 1; }
    for subnet in $proxy_cidrs; do
        cidr "$subnet" 1 || { fail '代理子网须为规范的网络 CIDR，例如 192.168.50.0/24。'; return 1; }
    done
    if [ "$lan_access" = 1 ]; then
        lan_info || { fail '未能识别主 LAN 网桥及 IPv4 子网。'; return 1; }
    fi
}
toml_string() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
generate_config() {
    [ -s "$ET_CONF/instance_id" ] || cat /proc/sys/kernel/random/uuid > "$ET_CONF/instance_id"
    {
        printf 'instance_name = "koolshare"\ninstance_id = "%s"\nhostname = "%s"\n' "$(cat "$ET_CONF/instance_id")" "$hostname"
        if [ "$dhcp" = 1 ]; then printf 'dhcp = true\n'; else printf 'dhcp = false\nipv4 = "%s"\n' "$ipv4"; fi
        printf 'listeners = ["tcp://0.0.0.0:%s", "udp://0.0.0.0:%s"]\n' "$port" "$port"
        printf '[network_identity]\nnetwork_name = "%s"\nnetwork_secret = "%s"\n' "$network" "$(toml_string "$secret")"
        for peer in $peers; do printf '[[peer]]\nuri = "%s"\n' "$peer"; done
        for subnet in $proxy_cidrs; do printf '[[proxy_network]]\ncidr = "%s"\nallow = ["tcp", "udp", "icmp"]\n' "$subnet"; done
        # 限制共享中继与自动 UPnP；子网代理采用 EasyTier 用户态转发。
        printf '[flags]\ndev_name = "etks0"\nmtu = %s\nenable_encryption = true\nenable_ipv6 = false\nprivate_mode = true\ndisable_upnp = true\nproxy_forward_by_system = false\n' "$mtu"
    } > "$ET_CONF/config.pending"
    "$ET_CORE" -c "$ET_CONF/config.pending" --disable-env-parsing --check-config > /dev/null 2>&1 9>&- || {
        rm -f "$ET_CONF/config.pending"; fail 'EasyTier 核心拒绝配置，原服务保持运行。'; return 1;
    }
}
read_request() {
    # 一次性请求只占一个 dbus 项；取出后立即删除，不保存密码到长期 dbus 配置。
    encoded=$(dbus get "$ET_REQUEST_KEY")
    dbus remove "$ET_REQUEST_KEY"
    [ "${#encoded}" -le 8192 ] || { fail '配置请求过长。'; return 1; }
    printf '%s' "$encoded" | base64 -d > "$ET_RUN/request" 2>/dev/null || { fail '配置请求编码无效。'; return 1; }
    enable=; network=; hostname=; dhcp=; ipv4=; peers=; port=; mtu=
    proxy_cidrs=; open_port=; allow_router=; lan_access=; secret_b64=
    while IFS= read -r line; do
        # read 直接使用 IFS='=' 会吞掉 Base64 尾部的等号。
        key=${line%%=*}
        value=${line#*=}
        case "$key" in
            enable) enable=$value ;; network) network=$value ;; hostname) hostname=$value ;;
            dhcp) dhcp=$value ;; ipv4) ipv4=$value ;; peers) peers=$value ;; port) port=$value ;;
            mtu) mtu=$value ;; proxy_cidrs) proxy_cidrs=$value ;; open_port) open_port=$value ;;
            allow_router) allow_router=$value ;; lan_access) lan_access=$value ;; secret_b64) secret_b64=$value ;;
            *) rm -f "$ET_RUN/request"; fail '配置请求包含未知字段。'; return 1 ;;
        esac
    done < "$ET_RUN/request"
    rm -f "$ET_RUN/request"
    validate || return 1
    secret=$(cat "$ET_CONF/secret" 2>/dev/null)
    if [ -n "$secret_b64" ]; then
        printf '%s' "$secret_b64" | base64 -d > "$ET_RUN/secret.pending" 2>/dev/null || { fail '密码编码无效。'; return 1; }
        secret_size=$(wc -c < "$ET_RUN/secret.pending")
        # 允许可打印 ASCII（含引号、反斜杠、美元符号），TOML 专门转义且禁用环境展开。
        if [ "$secret_size" -lt 8 ] || [ "$secret_size" -gt 128 ] ||
            [ "$(LC_ALL=C tr -d '\040-\176' < "$ET_RUN/secret.pending" | wc -c)" -ne 0 ]; then
            rm -f "$ET_RUN/secret.pending"; fail '密码须为 8–128 个可打印 ASCII 字符。'; return 1
        fi
        secret=$(cat "$ET_RUN/secret.pending"); rm -f "$ET_RUN/secret.pending"
    fi
    [ "$enable" != 1 ] || [ -n "$secret" ] || { fail '首次启用须设置网络密码。'; return 1; }
    generate_config
}
is_running() {
    pid=$(cat "$ET_RUN/core.pid" 2>/dev/null)
    case "$pid" in ''|*[!0-9]*) return 1 ;; esac
    [ -r "/proc/$pid/cmdline" ] && kill -0 "$pid" 2>/dev/null || return 1
    tr '\000' '\n' < "/proc/$pid/cmdline" | grep -Fx "$ET_CORE" > /dev/null || return 1
    tr '\000' '\n' < "/proc/$pid/cmdline" | grep -Fx "$ET_CONF/config.toml" > /dev/null
}
fw_clean() {
    for spec in 'filter INPUT ETKS_IN' 'filter FORWARD ETKS_FWD' 'nat POSTROUTING ETKS_NAT'; do
        set -- $spec
        while iptables -w -t "$1" -D "$2" -j "$3" 2>/dev/null; do :; done
        iptables -w -t "$1" -F "$3" 2>/dev/null
        iptables -w -t "$1" -X "$3" 2>/dev/null
    done
    return 0
}
fw_apply() {
    fw_clean
    is_running || return 0
    load_values
    iptables -w -N ETKS_IN || return 1
    # 即使开放虚拟网卡访问，也禁止从非回环接口访问无鉴权的 RPC。
    iptables -w -A ETKS_IN ! -i lo -p tcp --dport 15888 -j DROP || return 1
    if [ "$open_port" = 1 ]; then
        iptables -w -A ETKS_IN -p tcp --dport "$port" -j ACCEPT || return 1
        iptables -w -A ETKS_IN -p udp --dport "$port" -j ACCEPT || return 1
    fi
    if [ "$allow_router" = 1 ]; then iptables -w -A ETKS_IN -i etks0 -j ACCEPT || return 1; fi
    if [ "$allow_router" = 0 ]; then
        iptables -w -A ETKS_IN -i etks0 -m state --state ESTABLISHED,RELATED -j ACCEPT || return 1
        iptables -w -A ETKS_IN -i etks0 -j DROP || return 1
    fi
    iptables -w -I INPUT 1 -j ETKS_IN || return 1
    if [ "$lan_access" = 1 ]; then
        lan_info || return 1
        iptables -w -N ETKS_FWD &&
        iptables -w -A ETKS_FWD -i "$lan_if" -o etks0 -s "$lan_cidr" -j ACCEPT &&
        iptables -w -A ETKS_FWD -i etks0 -o "$lan_if" -d "$lan_cidr" -m state --state ESTABLISHED,RELATED -j ACCEPT &&
        iptables -w -I FORWARD 1 -j ETKS_FWD &&
        iptables -w -t nat -N ETKS_NAT &&
        iptables -w -t nat -A ETKS_NAT -s "$lan_cidr" -o etks0 -j MASQUERADE &&
        iptables -w -t nat -I POSTROUTING 1 -j ETKS_NAT || return 1
    fi
}
stop_core() {
    if is_running; then
        kill "$pid" 2>/dev/null
        count=0
        while is_running && [ "$count" -lt 5 ]; do sleep 1; count=$((count + 1)); done
        if is_running; then kill -9 "$pid" 2>/dev/null; fi
    fi
    rm -f "$ET_RUN/core.pid"
    fw_clean
    log '服务已停止。'
}
start_core() {
    [ "$(get enable)" = 1 ] || return 0
    is_running && return 0
    [ -s "$ET_CONF/config.toml" ] || { fail '尚未保存有效配置。'; return 1; }
    if [ ! -c "$ET_TUN" ]; then
        modprobe tun 2>/dev/null
        if [ -d /sys/class/misc/tun ]; then
            mkdir -p "$(dirname "$ET_TUN")"
            mknod "$ET_TUN" c 10 200 2>/dev/null
            chmod 600 "$ET_TUN" 2>/dev/null
        fi
    fi
    [ -c "$ET_TUN" ] || { fail '固件未提供 /dev/net/tun。'; return 1; }
    # 子进程关闭锁描述符；stdout 丢弃以避免上游 info 日志输出完整配置。
    "$ET_CORE" -c "$ET_CONF/config.toml" --disable-env-parsing \
        --rpc-portal 127.0.0.1:15888 --rpc-portal-whitelist 127.0.0.1/32 \
        --console-log-level off --file-log-level warn --file-log-dir "$ET_RUN/logs" \
        --file-log-size 1 --file-log-count 2 > /dev/null 2>&1 < /dev/null 9>&- &
    echo "$!" > "$ET_RUN/core.pid"
    sleep 2
    is_running || { fail '核心启动失败；请检查端口占用、TUN 或固件兼容性。'; return 1; }
    fw_apply || { stop_core; fail '防火墙规则配置失败，服务已停止。'; return 1; }
    put last_error ''; log '服务已启动，RPC 仅监听 127.0.0.1:15888。'
}
watchdog_set() {
    cru d easytier_watchdog 2>/dev/null
    if [ "$(get enable)" = 1 ]; then
        cru a easytier_watchdog '*/2 * * * * /koolshare/scripts/easytier_config.sh watchdog' || return 1
    fi
}
save_config() {
    read_request || return 1
    stop_core
    # 显式字段赋值，避免 eval 或任意变量展开。
    put enable "$enable"; put network "$network"; put hostname "$hostname"; put dhcp "$dhcp"
    put ipv4 "$ipv4"; put peers "$peers"; put port "$port"; put mtu "$mtu"
    put proxy_cidrs "$proxy_cidrs"; put open_port "$open_port"
    put allow_router "$allow_router"; put lan_access "$lan_access"
    printf '%s' "$secret" > "$ET_CONF/secret"
    mv -f "$ET_CONF/config.pending" "$ET_CONF/config.toml" || return 1
    chmod 600 "$ET_CONF/secret" "$ET_CONF/config.toml"
    put last_error ''; log '配置校验通过并已保存。'
    watchdog_set || { fail '无法创建服务守护任务。'; return 1; }
    start_core
}
cli_query() {
    "$ET_CLI" --rpc-portal 127.0.0.1:15888 "$@" > "$ET_RUN/query" 2>&1 9>&- &
    query_pid=$!
    (sleep 3; kill "$query_pid" 2>/dev/null) 9>&- &
    timer_pid=$!
    wait "$query_pid"; query_rc=$?
    kill "$timer_pid" 2>/dev/null; wait "$timer_pid" 2>/dev/null
    if [ "$query_rc" = 0 ]; then head -c 3500 "$ET_RUN/query"; else printf 'RPC 查询失败或超时。\n'; fi
    rm -f "$ET_RUN/query"
}
snapshot() {
    if [ -s "$ET_CONF/secret" ]; then put secret_set 1; else put secret_set 0; fi
    if is_running; then
        put state running
        { printf '【本机节点】\n'; cli_query node info; printf '\n【对等节点】\n'; cli_query peer;
          printf '\n【路由】\n'; cli_query route; } > "$ET_RUN/status"
    else
        if [ "$(get enable)" = 1 ]; then put state error; else put state stopped; fi
        printf '服务尚未运行。\n' > "$ET_RUN/status"
    fi
    put status_b64 "$(head -c 9500 "$ET_RUN/status" | base64 | tr -d '\n')"
    put log_b64 "$(tail -c 4000 "$ET_RUN/control.log" 2>/dev/null | base64 | tr -d '\n')"
}
