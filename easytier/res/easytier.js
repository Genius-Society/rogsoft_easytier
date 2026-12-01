/* Koolshare 页面只提交一次性请求，状态文字不作为 HTML 执行。 */
(function () {
    'use strict';
    var keys = ['enable', 'network', 'hostname', 'dhcp', 'ipv4', 'peers', 'port', 'mtu',
        'proxy_cidrs', 'open_port', 'allow_router', 'lan_access'];
    var checks = ['enable', 'dhcp', 'open_port', 'allow_router', 'lan_access'];
    var busy = false;
    var secretSet = false;
    function el(id) { return document.getElementById(id); }
    function message(text) { el('et_message').textContent = text; }
    function b64(text) { return window.btoa(unescape(encodeURIComponent(text))); }
    function unb64(text) {
        try { return decodeURIComponent(escape(window.atob(text || ''))); }
        catch (e) { return '状态编码无效，请重新刷新。'; }
    }
    function updateFields() { el('ipv4_row').hidden = el('dhcp').checked; }
    function setBusy(value) {
        busy = value;
        ['et_save', 'et_disable', 'et_refresh'].forEach(function (id) { el(id).disabled = value; });
    }
    function readState(loadForm) {
        return $.ajax({ url: '/_api/easytier_', dataType: 'json', cache: false, timeout: 10000 }).then(function (data) {
            var state = data.result && data.result[0] || {};
            var status = state.easytier_state || 'stopped';
            el('et_state').textContent = { running: '进程运行中', stopped: '已停用', error: '启动异常' }[status] || '状态未知';
            el('et_state').setAttribute('data-state', status);
            el('et_status').textContent = unb64(state.easytier_status_b64) || '尚无状态';
            el('et_log').textContent = unb64(state.easytier_log_b64) || '尚无日志';
            secretSet = state.easytier_secret_set === '1';
            el('secret_hint').textContent = secretSet ? '已保存密码；留空保留原密码，填写则替换。' : '首次启用须设置密码。8–128 个可打印 ASCII 字符。';
            el('et_version').textContent = '插件 ' + (state.easytier_version || '1.0.0') + ' / 核心 ' + (state.easytier_core_version || '2.6.4');
            if (state.easytier_last_error) { message(state.easytier_last_error); }
            if (loadForm) {
                keys.forEach(function (key) {
                    var value = state['easytier_' + key] || '';
                    if (checks.indexOf(key) >= 0) { el(key).checked = value === '1'; }
                    else { el(key).value = (key === 'peers' || key === 'proxy_cidrs') ? value.replace(/\s+/g, '\n') : value; }
                });
                el('secret').value = '';
                updateFields();
            }
            return state;
        });
    }
    function action(name, fields, reload) {
        if (busy) { return; }
        setBusy(true);
        var requestId = Date.now() % 100000000;
        if (fields && fields.easytier_request) {
            fields['easytier_request_' + requestId] = fields.easytier_request;
            delete fields.easytier_request;
        }
        return $.ajax({
            url: '/_api/', type: 'POST', dataType: 'json', timeout: 25000,
            data: JSON.stringify({ id: requestId, method: 'easytier_config.sh', params: [name], fields: fields || {} })
        }).then(function () { return readState(reload); }).then(function (state) {
            if (name !== 'status') {
                if (state.easytier_reply_id === String(requestId) && state.easytier_reply_ok === '1') {
                    message(name === 'disable' ? '服务已停用。' : '配置已保存并应用。');
                } else { message(state.easytier_reply_message || '操作未确认完成，请刷新状态后重试。'); }
            }
        }).fail(function () { message('请求失败或超时，请刷新状态后重试。'); }).always(function () { setBusy(false); });
    }
    function submit(event) {
        event.preventDefault();
        if (busy) { return; }
        var lines = [];
        var secret = el('secret').value;
        if (secret && !/^[\x20-\x7e]{8,128}$/.test(secret)) { message('密码须为 8–128 个可打印 ASCII 字符。'); el('secret').focus(); return; }
        if (el('enable').checked && !secretSet && !secret) { message('首次启用须设置网络密码。'); el('secret').focus(); return; }
        keys.forEach(function (key) {
            var value = checks.indexOf(key) >= 0 ? (el(key).checked ? '1' : '0') : el(key).value.trim();
            if (key === 'peers' || key === 'proxy_cidrs') { value = value.replace(/\s+/g, ' '); }
            lines.push(key + '=' + value);
        });
        lines.push('secret_b64=' + b64(secret));
        message('正在校验并应用配置……');
        action('apply', { easytier_request: b64(lines.join('\n') + '\n') }, false).then(function () {
            // 保存成功后清除浏览器中的密码；失败时保留输入以便修正。
            if (el('et_message').textContent === '配置已保存并应用。') { el('secret').value = ''; }
        });
    }
    $(function () {
        if (typeof show_menu === 'function') {
            show_menu(function () {
                if (typeof tabtitle !== 'undefined') {
                    tabtitle[tabtitle.length - 1] = ['', 'EasyTier'];
                    tablink[tablink.length - 1] = ['', 'Module_easytier.asp'];
                }
            });
        }
        el('et_form').addEventListener('submit', submit);
        el('dhcp').addEventListener('change', updateFields);
        el('et_disable').addEventListener('click', function () { action('disable', {}, true); });
        el('et_refresh').addEventListener('click', function () { action('status', {}, false); });
        readState(true).then(function () { action('status', {}, false); }).fail(function () { message('无法读取软件中心配置。'); });
        window.setInterval(function () { if (!document.hidden) { action('status', {}, false); } }, 15000);
    });
}());
