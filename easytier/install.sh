#!/bin/sh
# 安装范围仅限本插件；升级保留 configs/easytier 和非敏感 dbus 配置。
ET_ROOT=${ET_ROOT:-/koolshare}
ET_RUN=${ET_RUN:-/tmp/easytier}
# 软中心以 start-stop-daemon 后台执行本脚本，stdout 不可见；
# 关键信息同时写入软件中心安装日志，失败时可在安装页面直接看到原因。
INSTALL_LOG=/tmp/upload/soft_install_log.txt
say() {
	printf '%s\n' "$*"
	{ printf '%s\n' "$*" >>"$INSTALL_LOG"; } 2>/dev/null || :
}
# 覆盖安装时旧服务的守护任务可能瞬态持锁；等待至多 60 秒而非立即失败。
lock_wait() {
	n=0
	while ! flock -n "$1" 2>/dev/null; do
		n=$((n + 1))
		[ "$n" -lt 60 ] || return 1
		sleep 1
	done
	return 0
}
[ -f "$ET_ROOT/scripts/base.sh" ] || {
	say '未检测到 Koolshare 软件中心。'
	exit 1
}
. "$ET_ROOT/scripts/base.sh"
set -eu
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
case "$(uname -m)" in aarch64) ;; *)
	say '需要 ARM64 内核（RT-AX86U HND 平台）。'
	exit 1
	;;
esac
# for tool in dbus nvram cru flock iptables ip base64 md5sum awk sed grep tr wc df du cut; do
# 	command -v "$tool" >/dev/null 2>&1 || {
# 		say "缺少固件工具：$tool"
# 		exit 1
# 	}
# done
(cd "$DIR" && md5sum -c md5sumS >/dev/null) || {
	say '安装文件校验失败，请重新下载或重新构建安装包。'
	exit 1
}
chmod 755 "$DIR/bin/easytier-core" "$DIR/bin/easytier-cli"
"$DIR/bin/easytier-core" --version || {
	say '核心无法在当前固件上运行。'
	exit 1
}
"$DIR/bin/easytier-cli" --version || {
	say 'CLI 无法在当前固件上运行。'
	exit 1
}
core_version=$("$DIR/bin/easytier-core" --version 2>/dev/null | awk 'NR==1 {print $NF}')
case "$core_version" in '' | *[!0-9.]*) core_version=2.6.4 ;; esac
available=$(df -Pk "$ET_ROOT" | awk 'END {print $4}')
required=$(du -sk "$DIR" | awk '{print $1*2+2048}')
[ "$available" -ge "$required" ] || {
	say "JFFS 空间不足，需要约 ${required} KB 可用空间。"
	exit 1
}
umask 077
mkdir -p "$ET_RUN"
chmod 700 "$ET_RUN"
exec 8>"$ET_RUN/install.lock"
lock_wait 8 || {
	say '已有安装任务正在执行，请稍后重试安装。'
	exit 1
}
stage="$ET_ROOT/.easytier-install.$$"
mkdir -p "$stage/new" "$stage/old"
: >"$stage/touched"
done_install=0
service_stopped=0
rollback() {
	code=$?
	trap - EXIT HUP INT TERM
	if [ "$done_install" = 0 ]; then
		while IFS= read -r rel; do
			rm -f "$ET_ROOT/$rel"
			if [ -f "$stage/old/$rel" ]; then mv -f "$stage/old/$rel" "$ET_ROOT/$rel"; fi
		done <"$stage/touched"
		say '安装未完成，已还原替换前的文件。'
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
	cp "$DIR/$source" "$stage/new/$rel" || {
		say "安装包内容不完整：$source"
		exit 1
	}
	case "$rel" in bin/* | *.sh) chmod 755 "$stage/new/$rel" ;; *) chmod 644 "$stage/new/$rel" ;; esac
done
exec 9>"$ET_RUN/service.lock"
lock_wait 9 || {
	say '服务正在执行其他操作，请稍后重试安装。'
	exit 1
}
if [ -f "$ET_ROOT/scripts/easytier_lib.sh" ]; then
	if . "$ET_ROOT/scripts/easytier_lib.sh"; then
		prepare || :
		# 旧版本库的 iptables 清理在部分固件上会返回非零，set -e 下会静默中止安装；
		# 放在条件上下文中执行，失败只提示，不阻断覆盖安装。
		if ! stop_core; then
			say '停止旧服务时出现错误，将在替换文件后重试。'
		fi
		service_stopped=1
	else
		say '旧版插件脚本异常，未停止旧服务。'
	fi
fi
for rel in $files; do
	printf '%s\n' "$rel" >>"$stage/touched"
	if [ -f "$ET_ROOT/$rel" ]; then
		mv -f "$ET_ROOT/$rel" "$stage/old/$rel" || {
			say "无法备份旧文件：$rel"
			exit 1
		}
	fi
	mv -f "$stage/new/$rel" "$ET_ROOT/$rel" || {
		say "无法替换安装文件：$rel"
		exit 1
	}
done
. "$ET_ROOT/scripts/easytier_lib.sh" || {
	say '安装文件损坏：easytier_lib.sh 无法加载。'
	exit 1
}
prepare || {
	say '无法创建插件配置目录。'
	exit 1
}
defaults || {
	say '无法写入插件默认配置。'
	exit 1
}
put version "$(cat "$DIR/version")" || {
	say '无法写入插件版本。'
	exit 1
}
{
	put core_version "$core_version"
	dbus set softcenter_module_easytier_install=1
	dbus set softcenter_module_easytier_name=easytier
	dbus set softcenter_module_easytier_title=EasyTier
	dbus set 'softcenter_module_easytier_description=EasyTier 异地组网与子网代理'
	dbus set "softcenter_module_easytier_version=$(cat "$DIR/version")"
	dbus set softcenter_module_easytier_home_url=Module_easytier.asp
} || {
	say '软件中心登记失败（dbus）。'
	exit 1
}
done_install=1
flock -u 9
exec 9>&-
say 'EasyTier 插件安装完成。'
if is_running; then
	# 旧核心若因停止失败仍在运行，重启以切换到新二进制。
	"$ET_ROOT/scripts/easytier_config.sh" restart 8>&- || say '文件已安装，服务重启失败，请在页面查看错误。'
else
	"$ET_ROOT/scripts/easytier_config.sh" boot 8>&- || say '文件已安装，服务尚未运行，请在页面查看错误。'
fi
