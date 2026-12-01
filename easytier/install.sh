#!/bin/sh
# 安装范围仅限本插件；升级保留 configs/easytier 和非敏感 dbus 配置。
ET_ROOT=${ET_ROOT:-/koolshare}
ET_RUN=${ET_RUN:-/tmp/easytier}
[ -f "$ET_ROOT/scripts/base.sh" ] || { echo '未检测到 Koolshare 软件中心。'; exit 1; }
. "$ET_ROOT/scripts/base.sh"
set -eu
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
case "$(uname -m)" in aarch64) ;; *) echo '需要 ARM64 内核（RT-AX86U HND 平台）。'; exit 1 ;; esac
for tool in dbus nvram cru flock iptables ip base64 sha256sum awk sed grep tr wc df du cut; do
    command -v "$tool" > /dev/null 2>&1 || { echo "缺少固件工具：$tool"; exit 1; }
done
(cd "$DIR" && sha256sum -c SHA256SUMS > /dev/null) || { echo '安装文件校验失败。'; exit 1; }
chmod 755 "$DIR/bin/easytier-core" "$DIR/bin/easytier-cli"
"$DIR/bin/easytier-core" --version || { echo '核心无法在当前固件上运行。'; exit 1; }
"$DIR/bin/easytier-cli" --version || { echo 'CLI 无法在当前固件上运行。'; exit 1; }
available=$(df -Pk "$ET_ROOT" | awk 'END {print $4}')
required=$(du -sk "$DIR" | awk '{print $1*2+2048}')
[ "$available" -ge "$required" ] || { echo "JFFS 空间不足，需要约 ${required} KB 可用空间。"; exit 1; }
umask 077
mkdir -p "$ET_RUN"
chmod 700 "$ET_RUN"
exec 8> "$ET_RUN/install.lock"
flock -n 8 || { echo '已有安装任务。'; exit 1; }
stage="$ET_ROOT/.easytier-install.$$"
mkdir -p "$stage/new" "$stage/old"
: > "$stage/touched"
done_install=0
service_stopped=0
rollback() {
    code=$?
    trap - EXIT HUP INT TERM
    if [ "$done_install" = 0 ]; then
        while IFS= read -r rel; do
            rm -f "$ET_ROOT/$rel"
            if [ -f "$stage/old/$rel" ]; then mv -f "$stage/old/$rel" "$ET_ROOT/$rel"; fi
        done < "$stage/touched"
        echo '安装未完成，已还原替换前的文件。'
    fi
    rm -rf "$stage"
    flock -u 9 2>/dev/null || :
    exec 9>&-
    if [ "$done_install" = 0 ] && [ "$service_stopped" = 1 ] && [ -x "$ET_ROOT/scripts/easytier_config.sh" ]; then
        "$ET_ROOT/scripts/easytier_config.sh" boot 8>&- || :
    fi
    exit "$code"
}
trap rollback EXIT
trap 'exit 1' HUP INT TERM
files='bin/easytier-core bin/easytier-cli scripts/easytier_config.sh scripts/easytier_lib.sh init.d/S99easytier.sh init.d/N99easytier.sh res/easytier.js res/icon-easytier.png webs/Module_easytier.asp easytier/version easytier/licenses/EasyTier-LICENSE easytier/licenses/THIRD_PARTY.md scripts/uninstall_easytier.sh'
for rel in $files; do
    case "$rel" in
        easytier/version) source=version ;;
        easytier/licenses/*) source="licenses/${rel##*/}" ;;
        scripts/uninstall_easytier.sh) source=uninstall.sh ;;
        *) source=$rel ;;
    esac
    mkdir -p "$stage/new/$(dirname "$rel")" "$stage/old/$(dirname "$rel")" "$ET_ROOT/$(dirname "$rel")"
    cp "$DIR/$source" "$stage/new/$rel"
    case "$rel" in bin/*|*.sh) chmod 755 "$stage/new/$rel" ;; *) chmod 644 "$stage/new/$rel" ;; esac
done
exec 9> "$ET_RUN/service.lock"
flock -n 9 || { echo '服务正在执行其他操作，请稍后重试安装。'; exit 1; }
if [ -f "$ET_ROOT/scripts/easytier_lib.sh" ]; then
    . "$ET_ROOT/scripts/easytier_lib.sh"
    prepare
    stop_core
    service_stopped=1
fi
for rel in $files; do
    printf '%s\n' "$rel" >> "$stage/touched"
    [ ! -f "$ET_ROOT/$rel" ] || mv -f "$ET_ROOT/$rel" "$stage/old/$rel"
    mv -f "$stage/new/$rel" "$ET_ROOT/$rel"
done
. "$ET_ROOT/scripts/easytier_lib.sh"
prepare
defaults
put version "$(cat "$DIR/version")"
put core_version 2.6.4
dbus set softcenter_module_easytier_install=1
dbus set softcenter_module_easytier_name=easytier
dbus set softcenter_module_easytier_title=EasyTier
dbus set 'softcenter_module_easytier_description=EasyTier 异地组网与子网代理'
dbus set "softcenter_module_easytier_version=$(cat "$DIR/version")"
dbus set softcenter_module_easytier_home_url=Module_easytier.asp
done_install=1
flock -u 9
exec 9>&-
echo 'EasyTier 插件安装完成。'
"$ET_ROOT/scripts/easytier_config.sh" boot 8>&- || echo '文件已安装，服务尚未运行，请在页面查看错误。'
