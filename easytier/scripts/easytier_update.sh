#!/bin/sh

# EasyTier 插件自动更新脚本
# 由 easytier_config.sh 的 check_update 动作同步调用：
# 下载新版本发布包 -> 校验 MD5 -> 交由 ks_tar_install.sh 安装。
# 安装包内的 install.sh 负责"热更新"：安装前若服务在运行，安装完成后自动拉起。
# 输出全部写入调用方指定的日志文件，退出码 0 表示成功。
# 用法: easytier_update.sh <tag_name> [md5]

KSROOT="${KSROOT:-/koolshare}"
. "${KSROOT}/scripts/base.sh"

DOWNLOAD_DIR="/tmp/upload"
PACKAGE_FILE="${DOWNLOAD_DIR}/easytier.tar.gz"
TAG="$1"
EXPECTED_MD5="$(printf '%s' "$2" | tr 'A-Z' 'a-z')"
DOWNLOAD_URL=""

[ -n "${TAG}" ] || {
	echo_date "更新失败：缺少版本号"
	exit 1
}
DOWNLOAD_URL="https://github.com/Genius-Society/rogsoft_easytier/releases/download/${TAG}/easytier.tar.gz"

mkdir -p "${DOWNLOAD_DIR}"

proxy_arg=""
if [ "$(dbus get merlinclash_enable 2>/dev/null)" = "1" ]; then
	proxy_arg="-x http://127.0.0.1:3333"
elif [ "$(dbus get ss_basic_enable 2>/dev/null)" = "1" ]; then
	proxy_arg="-x http://127.0.0.1:23456"
fi

download_ok=0
echo_date "正在下载 ${TAG} 安装包..."
if [ -n "${proxy_arg}" ]; then
	if curl -fsSL -m 600 ${proxy_arg} -o "${PACKAGE_FILE}" "${DOWNLOAD_URL}"; then
		download_ok=1
	else
		echo_date "经代理下载失败，尝试直连下载..."
	fi
fi
if [ "${download_ok}" -ne 1 ]; then
	if ! curl -fsSL -m 600 -o "${PACKAGE_FILE}" "${DOWNLOAD_URL}"; then
		echo_date "下载失败，已取消更新"
		rm -f "${PACKAGE_FILE}"
		exit 1
	fi
fi

if [ -n "${EXPECTED_MD5}" ]; then
	local_md5="$(md5sum "${PACKAGE_FILE}" | awk '{print $1}')"
	if [ "${local_md5}" != "${EXPECTED_MD5}" ]; then
		echo_date "MD5 校验失败（期望 ${EXPECTED_MD5}，实际 ${local_md5}），已取消更新"
		rm -f "${PACKAGE_FILE}"
		exit 1
	fi
	echo_date "MD5 校验通过"
else
	echo_date "发布信息未提供 MD5，跳过校验"
fi

echo_date "开始安装 ${TAG} ..."
dbus set soft_name="easytier.tar.gz"
if ! sh "${KSROOT}/scripts/ks_tar_install.sh"; then
	echo_date "安装失败，已取消更新"
	exit 1
fi
echo_date "更新流程结束"
exit 0
