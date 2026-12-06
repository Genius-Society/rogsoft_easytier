#!/bin/sh

# EasyTier 插件自动更新脚本（由 check_update 以后台独立进程启动）
# 完整流程：检查 GitHub 最新发布 -> 仅按发布包 MD5 判断 -> 下载 -> 校验 -> 安装。
# 输出由启动方逐行追加到 UPDATE_LOG，前端轮询 get_update_log 增量展示；
# 结束时把最终状态（success/failed）写入 UPDATE_STATUS_FILE，日志中不写结束标记。
# 安装包内的 install.sh 负责"热更新"：安装前若服务在运行，安装完成后自动拉起。

KSROOT="${KSROOT:-/koolshare}"
. "${KSROOT}/scripts/base.sh"

UPDATE_LOG="${UPDATE_LOG:-/tmp/easytier-update.log}"
UPDATE_STATUS_FILE="${UPDATE_STATUS_FILE:-/tmp/easytier-update.status}"
DOWNLOAD_DIR="/tmp/upload"
PACKAGE_FILE="${DOWNLOAD_DIR}/easytier.tar.gz"
API_URL="https://api.github.com/repos/Genius-Society/rogsoft_easytier/releases/latest"

final_status="failed"
reinstalled="0"
# 结束时把最终状态（success/failed）与是否发生过重装（1/0）写入状态文件，
# 日志中不写结束标记；前端据此判断是否要自动刷新页面。
trap 'printf "%s\n%s\n" "${final_status}" "${reinstalled}" >"${UPDATE_STATUS_FILE}"' EXIT

echo_date "正在检查更新..."
release_json="$(curl -fsSL -m 25 -A 'Mozilla/5.0' "${API_URL}" 2>/dev/null)"
if [ -z "${release_json}" ]; then
	echo_date "获取最新发布信息失败，请检查路由器网络后重试"
	exit 1
fi

latest_tag="$(printf '%s' "${release_json}" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
latest_md5="$(printf '%s' "${release_json}" | sed -n 's/.*"body"[[:space:]]*:[[:space:]]*"[^"]*\([0-9a-fA-F]\{32\}\)[^"]*".*/\1/p' | tr 'A-Z' 'a-z')"
if [ -z "${latest_tag}" ]; then
	echo_date "无法解析发布信息，已取消更新"
	exit 1
fi
if [ -z "${latest_md5}" ]; then
	echo_date "发布信息未提供 MD5，无法判断是否更新，已取消"
	exit 1
fi

current_md5="$(dbus get easytier_md5 2>/dev/null | tr 'A-Z' 'a-z')"
need_update=0
if [ -z "${current_md5}" ]; then
	echo_date "未找到已安装发布包的 MD5 记录，将重新安装线上发布包"
	need_update=1
elif [ "${latest_md5}" != "${current_md5}" ]; then
	need_update=1
fi

if [ "${need_update}" -eq 0 ]; then
	echo_date "发布包 MD5 与已安装包一致，无需更新"
	final_status="success"
	exit 0
fi

echo_date "发布包 MD5 与已安装包不一致，开始自动更新..."
DOWNLOAD_URL="https://github.com/Genius-Society/rogsoft_easytier/releases/download/${latest_tag}/easytier.tar.gz"
mkdir -p "${DOWNLOAD_DIR}"

proxy_arg=""
if [ "$(dbus get merlinclash_enable 2>/dev/null)" = "1" ]; then
	proxy_arg="-x http://127.0.0.1:3333"
elif [ "$(dbus get ss_basic_enable 2>/dev/null)" = "1" ]; then
	proxy_arg="-x http://127.0.0.1:23456"
fi

download_ok=0
echo_date "正在下载 ${latest_tag} 安装包..."
# -# 输出进度条（写入日志，由前端逐行刷新展示；去掉 -s 以免进度被静音）。
if [ -n "${proxy_arg}" ]; then
	if curl -fL# -m 600 ${proxy_arg} -o "${PACKAGE_FILE}" "${DOWNLOAD_URL}"; then
		download_ok=1
	else
		echo_date "经代理下载失败，尝试直连下载..."
	fi
fi
if [ "${download_ok}" -ne 1 ]; then
	if ! curl -fL# -m 600 -o "${PACKAGE_FILE}" "${DOWNLOAD_URL}"; then
		echo_date "下载失败，已取消更新"
		rm -f "${PACKAGE_FILE}"
		exit 1
	fi
fi
echo_date "下载完成"

local_md5="$(md5sum "${PACKAGE_FILE}" | awk '{print $1}')"
if [ "${local_md5}" != "${latest_md5}" ]; then
	echo_date "MD5 校验失败（期望 ${latest_md5}，实际 ${local_md5}），已取消更新"
	rm -f "${PACKAGE_FILE}"
	exit 1
fi
echo_date "MD5 校验通过"

echo_date "开始安装 ${latest_tag} ..."
dbus set soft_name="easytier.tar.gz"
if ! sh "${KSROOT}/scripts/ks_tar_install.sh"; then
	echo_date "安装失败，已取消更新"
	exit 1
fi
reinstalled="1"
final_status="success"
exit 0
