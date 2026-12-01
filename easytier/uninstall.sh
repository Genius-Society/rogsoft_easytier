#!/bin/sh
ET_ROOT=${ET_ROOT:-/koolshare}
. "$ET_ROOT/scripts/base.sh"
. "$ET_ROOT/scripts/easytier_lib.sh"
prepare || exit 1
exec 9> "$ET_RUN/service.lock"
flock -n 9 || { echo '服务正在执行其他操作，请稍后重试卸载。'; exit 1; }
put enable 0
watchdog_set
stop_core
for rel in bin/easytier-core bin/easytier-cli scripts/easytier_config.sh scripts/easytier_lib.sh \
    init.d/S99easytier.sh init.d/N99easytier.sh res/easytier.js res/icon-easytier.png webs/Module_easytier.asp; do
    rm -f "$ET_ROOT/$rel"
done
# 卸载会清除网络密码；升级安装不会调用本脚本。
rm -rf "$ET_ROOT/configs/easytier" "$ET_ROOT/easytier" "$ET_RUN"
dbus list easytier_ | cut -d= -f1 | while IFS= read -r key; do
    case "$key" in easytier_*) dbus remove "$key" ;; esac
done
for key in install name title description version home_url; do dbus remove "softcenter_module_easytier_$key"; done
rm -f "$ET_ROOT/scripts/uninstall_easytier.sh"
echo 'EasyTier 已卸载。'
