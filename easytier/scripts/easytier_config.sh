#!/bin/sh
# Koolshare HTTP API: $1 = 请求编号，$2 = 动作；命令行模式仅传动作。
ET_ROOT=${ET_ROOT:-/koolshare}
. "$ET_ROOT/scripts/base.sh"
. "$ET_ROOT/scripts/easytier_lib.sh"
set -f
prepare || exit 1
action=${2:-${1:-status}}
if [ -n "$2" ]; then
    case "$1" in ''|*[!0-9]*) exit 1 ;; esac
    [ "${#1}" -le 10 ] || exit 1
    ET_REQUEST_KEY="easytier_request_$1"
fi
exec 9> "$ET_RUN/service.lock"
if ! flock -n 9; then
    if [ "$action" = apply ]; then dbus remove "$ET_REQUEST_KEY"; fi
    if [ -n "$2" ] && [ "$action" != status ]; then
        put reply_id "$1"; put reply_ok 0; put reply_message '服务正在处理其他操作，请稍后重试。'
    fi
    [ -z "$2" ] || http_response "$1"
    exit 1
fi
trap 'rm -f "$ET_RUN/request" "$ET_RUN/secret.pending" "$ET_CONF/config.pending"' EXIT
result=0
case "$action" in
    apply) save_config || result=$? ;;
    start|boot) watchdog_set; start_core || result=$? ;;
    restart) stop_core; start_core || result=$? ;;
    stop|kill) stop_core ;;
    disable) put enable 0; put last_error ''; watchdog_set; stop_core ;;
    watchdog) start_core || result=$? ;;
    firewall) fw_apply || { stop_core; fail '防火墙恢复失败，服务已停止。'; result=1; } ;;
    status) ;;
    *) fail '未知动作。'; result=1 ;;
esac
snapshot
if [ -n "$2" ] && [ "$action" != status ]; then
    put reply_id "$1"
    if [ "$result" = 0 ]; then put reply_ok 1; put reply_message ''; else put reply_ok 0; put reply_message "$(get last_error)"; fi
fi
[ -z "$2" ] || http_response "$1"
exit "$result"
