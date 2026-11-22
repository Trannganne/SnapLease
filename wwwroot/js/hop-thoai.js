/*
 * Hộp thoại giữa màn hình dùng chung cho toàn web, thay cho confirm()/alert() của trình duyệt
 * (hộp của trình duyệt luôn hiện ở mép trên màn hình).
 *   slConfirm(text, { ok, cancel, danger }) -> Promise<boolean>
 *   slAlert(text, kind)                       kind: 'success' | 'error' | 'info'
 * Form hoặc nút có data-confirm="..." sẽ tự hỏi lại bằng hộp thoại này trước khi gửi.
 */
(() => {
    'use strict';

    const ICONS = { success: 'bi-check-circle-fill', error: 'bi-exclamation-triangle-fill', info: 'bi-info-circle-fill', confirm: 'bi-question-circle-fill' };
    let current = null;

    function build(kind, text, buttons) {
        const overlay = document.createElement('div');
        overlay.className = 'sl-dialog-overlay';
        const box = document.createElement('div');
        box.className = 'sl-dialog sl-dialog-' + kind;
        box.setAttribute('role', kind === 'confirm' ? 'alertdialog' : 'dialog');
        box.setAttribute('aria-modal', 'true');

        const icon = document.createElement('i');
        icon.className = 'bi ' + (ICONS[kind] || ICONS.info) + ' sl-dialog-icon';
        icon.setAttribute('aria-hidden', 'true');
        const message = document.createElement('p');
        message.className = 'sl-dialog-text';
        message.textContent = text ?? '';
        const actions = document.createElement('div');
        actions.className = 'sl-dialog-actions';
        buttons.forEach(b => actions.appendChild(b));

        box.append(icon, message, actions);
        overlay.appendChild(box);
        return overlay;
    }

    function button(label, cssClass) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'btn ' + cssClass;
        b.textContent = label;
        return b;
    }

    function open(overlay, focus, onEscape) {
        current?.close?.();
        const previous = document.activeElement;
        document.body.appendChild(overlay);
        requestAnimationFrame(() => overlay.classList.add('show'));
        focus?.focus();
        const key = event => {
            if (event.key === 'Escape') { event.preventDefault(); onEscape(); }
            if (event.key === 'Tab') {
                const items = [...overlay.querySelectorAll('button')];
                const i = items.indexOf(document.activeElement);
                event.preventDefault();
                items[(i + (event.shiftKey ? items.length - 1 : 1)) % items.length]?.focus();
            }
        };
        document.addEventListener('keydown', key, true);
        const close = () => {
            document.removeEventListener('keydown', key, true);
            overlay.remove();
            if (current?.overlay === overlay) current = null;
            previous?.focus?.();
        };
        current = { overlay, close };
        return close;
    }

    window.slConfirm = function (text, options = {}) {
        return new Promise(resolve => {
            const cancel = button(options.cancel || 'Hủy', 'btn-outline-secondary');
            const ok = button(options.ok || 'Đồng ý', options.danger ? 'btn-danger' : 'btn-primary');
            const overlay = build('confirm', text, [cancel, ok]);
            let close;
            const finish = value => { close(); resolve(value); };
            close = open(overlay, ok, () => finish(false));
            cancel.addEventListener('click', () => finish(false));
            ok.addEventListener('click', () => finish(true));
            overlay.addEventListener('click', event => { if (event.target === overlay) finish(false); });
        });
    };

    window.slAlert = function (text, kind = 'info') {
        return new Promise(resolve => {
            const ok = button('Đóng', kind === 'error' ? 'btn-outline-danger' : 'btn-primary');
            const overlay = build(kind, text, [ok]);
            let timer = null;
            let close;
            const finish = () => { clearTimeout(timer); close(); resolve(); };
            close = open(overlay, ok, finish);
            ok.addEventListener('click', finish);
            overlay.addEventListener('click', event => { if (event.target === overlay) finish(); });
            // Thông báo thành công tự đóng; thông báo lỗi chờ người dùng đọc và bấm Đóng
            if (kind === 'success') timer = setTimeout(finish, 3500);
        });
    };

    // Dùng trong onclick của nút submit: onclick="return slXacNhanNut(this, 'Câu hỏi?')"
    // Lần bấm đầu hỏi lại; đồng ý thì bấm lại đúng nút đó để gửi kèm name/value của nút
    window.slXacNhanNut = function (btn, text, options = {}) {
        if (btn.dataset.daXacNhan === '1') { delete btn.dataset.daXacNhan; return true; }
        window.slConfirm(text, options).then(ok => {
            if (!ok) return;
            btn.dataset.daXacNhan = '1';
            btn.click();
        });
        return false;
    };

    // alert() còn sót trong các trang cũng hiện ở giữa màn hình
    window.alert = text => { window.slAlert(String(text ?? ''), 'error'); };

    // Form/nút có data-confirm: chặn lần gửi đầu, hỏi lại, đồng ý thì gửi tiếp đúng nút đã bấm
    document.addEventListener('click', async event => {
        const trigger = event.target.closest('[data-confirm]:is(button, input[type="submit"], a)');
        if (!trigger || trigger.dataset.confirmed === '1') return;
        event.preventDefault();
        event.stopImmediatePropagation();
        if (!await window.slConfirm(trigger.dataset.confirm, { danger: trigger.dataset.confirmDanger === '1' })) return;
        trigger.dataset.confirmed = '1';
        try { trigger.click(); } finally { setTimeout(() => delete trigger.dataset.confirmed, 0); }
    }, true);

    document.addEventListener('submit', async event => {
        const form = event.target;
        if (!(form instanceof HTMLFormElement) || !form.dataset.confirm || form.dataset.confirmed === '1') return;
        event.preventDefault();
        const submitter = event.submitter;
        if (!await window.slConfirm(form.dataset.confirm, { danger: form.dataset.confirmDanger === '1' })) return;
        form.dataset.confirmed = '1';
        form.requestSubmit(submitter && form.contains(submitter) ? submitter : undefined);
        delete form.dataset.confirmed;
    }, true);

    // Thông báo kết quả sau khi chuyển trang (TempData) hiện ở giữa màn hình
    document.addEventListener('DOMContentLoaded', async () => {
        const items = [...document.querySelectorAll('[data-flash]')].map(node => {
            const item = { text: node.textContent.trim(), kind: node.dataset.flash };
            node.remove();
            return item;
        });
        // Lỗi hiện trước, thành công hiện sau; lần lượt từng hộp
        items.sort((a, b) => (a.kind === 'error' ? 0 : 1) - (b.kind === 'error' ? 0 : 1));
        for (const item of items) if (item.text) await window.slAlert(item.text, item.kind);
    });
})();
