/*
 * Luồng nhận trả ở tab "Hoàn trả" của chi tiết hợp đồng.
 * Backend quyết định mọi quy tắc và phân quyền; file này chỉ dựng form đúng theo bước của hồ sơ:
 *   DANG_THUE, chưa có biên bản -> nhận đủ (POST nhan-lai) hoặc báo ngoại lệ (POST nhan-lai/ngoai-le)
 *   CHO_HOAN_TRA, chưa chốt     -> kiểm tra (PUT nhan-lai/kiem-tra), sửa giờ nhận (PUT nhan-lai/thoi-gian)
 */
(() => {
    'use strict';

    const page = document.getElementById('contract-page');
    const root = document.getElementById('return-workflow');
    const source = document.getElementById('return-workflow-data');
    if (!page || !root || !source) return;

    // Tạo phần tử bằng textContent để dữ liệu người dùng không bao giờ được hiểu là HTML
    function el(tag, props, ...children) {
        const node = document.createElement(tag);
        Object.entries(props || {}).forEach(([key, value]) => {
            if (value === undefined || value === null || value === false) return;
            if (key === 'class') node.className = value;
            else if (key === 'text') node.textContent = value;
            else if (key in node && key !== 'list') node[key] = value;
            else node.setAttribute(key, value === true ? '' : value);
        });
        children.flat(Infinity).forEach(child => { if (child) node.append(child); });
        return node;
    }

    // Ô tình trạng thiết bị: chọn trong danh sách, mặc định chưa chọn.
    // Giá trị đã ghi trước đó nằm ngoài danh sách vẫn được giữ làm một lựa chọn.
    const TINH_TRANG = ['Tốt, đầy đủ phụ kiện', 'Tốt', 'Trầy xước nhẹ', 'Thiếu phụ kiện', 'Hư hỏng', 'Cần kiểm tra thêm'];
    function conditionSelect(label, current) {
        return choiceSelect(label, TINH_TRANG, current, '-- Chọn tình trạng --', 'form-select form-select-sm');
    }

    // Ô chọn trong danh sách gợi ý thay cho ô tự gõ. Giá trị cũ ngoài danh sách vẫn được giữ làm một lựa chọn.
    function choiceSelect(label, options, current, placeholder = '-- Chọn --', cssClass = 'form-select', id) {
        const values = current && !options.includes(current) ? [...options, current] : options;
        const select = el('select', { class: cssClass, id, 'aria-label': label },
            el('option', { value: '', text: placeholder }),
            values.map(value => el('option', { value, text: value })));
        select.value = current || '';
        return select;
    }

    // Danh sách gợi ý dùng chung cho các ô lý do / mô tả trong luồng hợp đồng
    const GOI_Y = {
        moTaViPham: {
            HU_HONG: ['Trầy xước thân máy', 'Móp hoặc nứt vỏ máy', 'Ống kính bị trầy hoặc nứt', 'Màn hình bị trầy hoặc vỡ',
                'Máy không hoạt động, cần sửa chữa', 'Máy bị vào nước hoặc ẩm mốc'],
            THIEU_PHU_KIEN: ['Thiếu pin', 'Thiếu sạc hoặc cáp sạc', 'Thiếu nắp ống kính', 'Thiếu thẻ nhớ',
                'Thiếu dây đeo', 'Thiếu túi hoặc hộp đựng']
        },
        lyDoGhiNhanMuon: ['Khách trả máy ngoài giờ, nhân viên ghi nhận sau', 'Mạng hoặc hệ thống gián đoạn lúc nhận máy',
            'Nhân viên quên ghi nhận lúc nhận máy', 'Ghi nhận nhầm thời điểm, cần sửa lại'],
        lyDoNgoaiLe: ['Khách báo làm mất thiết bị', 'Khách chưa mang trả thiết bị này', 'Khách hẹn trả thiết bị sau',
            'Thiết bị bị mất cắp, khách đã trình báo'],
        phuKien: ['Đầy đủ phụ kiện', 'Thiếu pin', 'Thiếu sạc hoặc cáp sạc', 'Thiếu nắp ống kính', 'Thiếu thẻ nhớ',
            'Thiếu dây đeo hoặc túi đựng', 'Phụ kiện bị hư hỏng'],
        moTaAnh: ['Ảnh tổng thể thiết bị', 'Ảnh số serial', 'Ảnh phụ kiện đi kèm', 'Ảnh vết trầy xước', 'Ảnh vị trí hư hỏng'],
        lyDoHuy: ['Thiết bị gặp sự cố, không có máy thay thế', 'Cửa hàng không đáp ứng được lịch thuê',
            'Chi nhánh tạm ngừng hoạt động', 'Thiên tai, sự cố bất khả kháng'],
        canCuHuy: ['Theo biên bản kiểm tra thiết bị', 'Theo xác nhận của quản lý cửa hàng',
            'Theo thông báo tạm ngừng hoạt động của chi nhánh', 'Đã liên hệ và thông báo cho khách'],
        kenhLienHe: ['Điện thoại', 'Zalo', 'Tin nhắn SMS', 'Email', 'Thông báo trên ứng dụng'],
        ketQuaLienHe: ['Không liên lạc được với khách', 'Khách không nghe máy, không phản hồi tin nhắn',
            'Khách hẹn đến nhận máy sau', 'Khách xác nhận không thuê nữa'],
        ghiChuKhongDen: ['Đã gọi điện nhiều lần nhưng không liên lạc được', 'Đã nhắn tin và chờ quá giờ hẹn',
            'Khách xác nhận không đến nhận máy', 'Cửa hàng đã chuẩn bị máy, khách không đến']
    };

    const pad = n => String(n).padStart(2, '0');
    const toInputValue = date =>
        `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
    const showTime = value => {
        if (!value) return '—';
        const m = String(value).match(/^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})/);
        return m ? `${m[3]}/${m[2]}/${m[1]} ${m[4]}:${m[5]}` : String(value);
    };

    // Cùng nội dung thì giữ nguyên mã thao tác: gửi lại sau lỗi mạng không tạo biên bản thứ hai
    const operations = new Map();
    function operationFor(key, payload) {
        const content = key + JSON.stringify(payload);
        if (!operations.has(content)) {
            operations.set(content, crypto.randomUUID ? crypto.randomUUID()
                : Date.now() + '-' + Math.random().toString(36).slice(2));
        }
        return operations.get(content);
    }

    function explain(status, data) {
        if (data && data.loi) return data.loi;
        const codes = {
            CANCELLATION_NOT_ELIGIBLE: 'Hợp đồng không đủ điều kiện hủy: chỉ hủy được khi đã ký, chưa bàn giao máy và khách đã đồng ý điều khoản hiện hành.',
            EXCEPTION_BASIS_REQUIRED: 'Nhân viên chỉ hủy được khi có căn cứ ngoại lệ.',
            NO_SHOW_NOT_ELIGIBLE: 'Chưa đủ điều kiện xác nhận khách không đến: phải quá giờ hẹn ít nhất 2 giờ và chưa bàn giao máy.',
            APPOINTMENT_CHANGED: 'Giờ hẹn đã thay đổi. Vui lòng tải lại trang.',
            NO_SHOW_VERSION_CONFLICT: 'Hồ sơ xác minh đã có thay đổi mới. Vui lòng tải lại trang rồi xác minh lại.'
        };
        if (data && codes[data.code]) return codes[data.code];
        if (status === 401) return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
        if (status === 403) return 'Bạn không có quyền thao tác trên hợp đồng này.';
        if (status === 409) return 'Hồ sơ đã thay đổi hoặc chưa đủ điều kiện. Vui lòng tải lại trang rồi kiểm tra.';
        if (status === 400) return 'Thông tin chưa hợp lệ. Vui lòng kiểm tra lại các ô đã nhập.';
        return 'Hệ thống chưa xử lý được yêu cầu. Vui lòng thử lại sau.';
    }

    async function send(path, method, payload) {
        const body = new URLSearchParams({ path, method, payload: JSON.stringify(payload) });
        const token = page.querySelector('input[name="__RequestVerificationToken"]')?.value || '';
        const response = await fetch(page.dataset.send, {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded', RequestVerificationToken: token },
            body
        });
        const text = await response.text();
        let data = null;
        try { data = text ? JSON.parse(text) : null; } catch { data = null; }
        if (!response.ok) throw new Error(explain(response.status, data));
        return data;
    }

    function message() {
        return el('div', { class: 'mt-2', role: 'alert' });
    }

    function showMessage(box, text, ok) {
        box.className = 'alert py-2 mt-3 mb-0 ' + (ok ? 'alert-success' : 'alert-danger');
        box.textContent = text;
    }

    // Gửi một thao tác: xác nhận, khóa nút trong lúc xử lý, thành công thì tải lại đúng tab
    async function submit(button, box, confirmText, action, doneText, tab = 'return') {
        if (!await window.slConfirm(confirmText)) return;
        const label = button.textContent;
        button.disabled = true;
        button.textContent = 'Đang xử lý...';
        try {
            await action();
            sessionStorage.setItem('contractActionDone', JSON.stringify({ text: doneText, tab }));
            location.hash = tab;
            location.reload();
        } catch (error) {
            showMessage(box, error.message || 'Không kết nối được hệ thống. Vui lòng thử lại.', false);
            button.disabled = false;
            button.textContent = label;
        }
    }

    function table(headers, rows) {
        return el('div', { class: 'table-responsive' },
            el('table', { class: 'table sl-workflow-table align-middle' },
                el('thead', {}, el('tr', {}, headers.map(text => el('th', { scope: 'col', text })))),
                el('tbody', {}, rows)));
    }

    function deviceCell(item) {
        return el('td', {},
            el('strong', { class: 'd-block', text: item.ten }),
            el('small', { class: 'muted', text: item.maThietBi }));
    }

    function heading(text, icon) {
        return el('div', { class: 'sl-workflow-heading' },
            el('h2', {}, el('i', { class: 'bi ' + icon, 'aria-hidden': 'true' }), ' ' + text));
    }

    /* ---------- Bước 1a: nhận đủ thiết bị ---------- */
    function receiveForm(data) {
        const box = message();
        const fields = data.thietBi.map((item, index) => ({
            item,
            serialId: 'return-serial-ok-' + index,
            serialOk: el('input', { type: 'checkbox', class: 'form-check-input', id: 'return-serial-ok-' + index }),
            condition: conditionSelect('Tình trạng khi nhận của ' + item.ten),
            damaged: el('input', { type: 'checkbox', class: 'form-check-input', 'aria-label': 'Có hư hỏng: ' + item.ten })
        }));

        const lateToggle = el('input', { type: 'checkbox', class: 'form-check-input', id: 'return-late' });
        const lateTime = el('input', { type: 'datetime-local', class: 'form-control', id: 'return-late-time', max: toInputValue(new Date()) });
        const lateReason = choiceSelect('Lý do ghi nhận muộn', GOI_Y.lyDoGhiNhanMuon, '', '-- Chọn lý do --', 'form-select', 'return-late-reason');
        const lateRow = el('div', { class: 'row g-2 mt-1', hidden: true },
            el('div', { class: 'col-md-5' }, el('label', { class: 'form-label', htmlFor: 'return-late-time', text: 'Thời điểm thực nhận' }), lateTime),
            el('div', { class: 'col-md-7' }, el('label', { class: 'form-label', htmlFor: 'return-late-reason', text: 'Lý do ghi nhận muộn' }), lateReason));
        lateToggle.addEventListener('change', () => { lateRow.hidden = !lateToggle.checked; });

        const button = el('button', { type: 'button', class: 'btn btn-primary', text: 'Xác nhận nhận đủ thiết bị' });
        button.addEventListener('click', () => {
            if (fields.some(f => !f.serialOk.checked)) return showMessage(box, 'Vui lòng xác nhận đúng serial cho tất cả thiết bị.', false);
            const empty = fields.find(f => !f.condition.value.trim());
            if (empty) return showMessage(box, 'Vui lòng chọn tình trạng khi nhận cho tất cả thiết bị.', false);

            const payload = {
                thietBi: fields.map(f => ({
                    maChiTietHopDong: f.item.maChiTiet,
                    tinhTrang: f.condition.value.trim(),
                    coHuHong: f.damaged.checked,
                    // API vẫn đối chiếu serial nên web tự gửi serial của máy đã bàn giao
                    soSerialDoiChieu: f.item.serial || null
                }))
            };
            if (lateToggle.checked) {
                if (!lateTime.value || !lateReason.value.trim()) return showMessage(box, 'Ghi nhận muộn cần thời điểm thực nhận và chọn lý do.', false);
                if (new Date(lateTime.value) > new Date()) return showMessage(box, 'Thời điểm thực nhận không được ở tương lai.', false);
                payload.thoiDiemThucNhan = lateTime.value + ':00';
                payload.lyDoGhiNhanMuon = lateReason.value.trim();
            }
            const body = { ...payload, operationId: operationFor('nhan-lai', payload) };
            submit(button, box, 'Xác nhận đã nhận đủ tất cả thiết bị? Hợp đồng sẽ chuyển sang bước kiểm tra.',
                () => send(`api/hop-dong/${encodeURIComponent(data.id)}/nhan-lai`, 'POST', body),
                'Đã ghi nhận nhận đủ thiết bị. Hãy kiểm tra thiết bị để hoàn tất.');
        });

        return el('div', {},
            el('p', { class: 'muted', text: 'Nhận đủ một lần cho toàn bộ thiết bị.' }),
            table(['Thiết bị', 'Tình trạng lúc giao', 'Xác nhận đúng serial đã giao *', 'Tình trạng khi nhận *', 'Hư hỏng'],
                fields.map(f => el('tr', {},
                    deviceCell(f.item),
                    el('td', { text: f.item.tinhTrangGiao || '—' }),
                    el('td', {}, el('div', { class: 'form-check' }, f.serialOk,
                        el('label', { class: 'form-check-label', htmlFor: f.serialId, text: f.item.serial || '—' }))),
                    el('td', {}, f.condition),
                    el('td', {}, f.damaged)))),
            el('div', { class: 'form-check mt-2' }, lateToggle,
                el('label', { class: 'form-check-label', htmlFor: 'return-late', text: 'Ghi nhận muộn (máy đã nhận từ trước)' })),
            lateRow,
            el('div', { class: 'sl-workflow-actions mt-3' }, button),
            box);
    }

    /* ---------- Bước 1b: báo mất hoặc thiếu thiết bị ---------- */
    function exceptionForm(data) {
        const box = message();
        const fields = data.thietBi.map(item => ({
            item,
            chosen: el('input', { type: 'checkbox', class: 'form-check-input', 'aria-label': 'Chọn ' + item.ten }),
            kind: el('select', { class: 'form-select form-select-sm', 'aria-label': 'Loại ngoại lệ của ' + item.ten },
                el('option', { value: 'THIEU_THIET_BI', text: 'Thiếu thiết bị' }),
                el('option', { value: 'BAO_MAT', text: 'Báo mất thiết bị' })),
            reason: choiceSelect('Lý do của ' + item.ten, GOI_Y.lyDoNgoaiLe, '', '-- Chọn lý do --', 'form-select form-select-sm')
        }));

        const button = el('button', { type: 'button', class: 'btn btn-outline-danger', text: 'Lập biên bản ngoại lệ' });
        button.addEventListener('click', () => {
            const selected = fields.filter(f => f.chosen.checked);
            if (!selected.length) return showMessage(box, 'Vui lòng chọn ít nhất một thiết bị.', false);
            if (selected.some(f => !f.reason.value.trim())) return showMessage(box, 'Vui lòng chọn lý do cho từng thiết bị đã chọn.', false);
            const payload = {
                thietBi: selected.map(f => ({
                    maChiTietHopDong: f.item.maChiTiet,
                    soSerial: f.item.serial,
                    loai: f.kind.value,
                    lyDo: f.reason.value.trim()
                }))
            };
            const body = { ...payload, operationId: operationFor('ngoai-le', payload) };
            submit(button, box, 'Lập biên bản ngoại lệ? Hợp đồng chỉ có một biên bản nhận trả, sau đó không thể nhận đủ trên trang này.',
                () => send(`api/hop-dong/${encodeURIComponent(data.id)}/nhan-lai/ngoai-le`, 'POST', body),
                'Đã lập biên bản ngoại lệ.');
        });

        return el('div', {},
            el('p', { class: 'muted', text: 'Chỉ dùng khi khách không trả đủ máy. Hợp đồng chỉ có một biên bản nhận trả nên hãy kiểm tra kỹ trước khi lập.' }),
            table(['Chọn', 'Thiết bị', 'Serial', 'Loại', 'Lý do *'],
                fields.map(f => el('tr', {},
                    el('td', {}, f.chosen),
                    deviceCell(f.item),
                    el('td', { text: f.item.serial || '—' }),
                    el('td', {}, f.kind),
                    el('td', {}, f.reason)))),
            el('div', { class: 'sl-workflow-actions mt-3' }, button),
            box);
    }

    function receiveStep(data) {
        const notHanded = data.thietBi.some(item => !item.daGiao);
        if (!data.thietBi.length || notHanded) {
            return el('p', { class: 'muted mb-0', text: 'Hợp đồng còn thiết bị chưa bàn giao nên chưa thể nhận trả.' });
        }
        const panels = { receive: receiveForm(data), exception: exceptionForm(data) };
        panels.exception.hidden = true;
        const tab = (key, text) => {
            const button = el('button', { type: 'button', class: 'btn btn-sm ' + (key === 'receive' ? 'btn-primary' : 'btn-outline-primary'), text });
            button.dataset.returnMode = key;
            button.setAttribute('aria-pressed', String(key === 'receive'));
            button.addEventListener('click', () => {
                Object.entries(panels).forEach(([name, panel]) => { panel.hidden = name !== key; });
                button.parentElement.querySelectorAll('button').forEach(b => {
                    const on = b === button;
                    b.className = 'btn btn-sm ' + (on ? 'btn-primary' : 'btn-outline-primary');
                    b.setAttribute('aria-pressed', String(on));
                });
            });
            return button;
        };
        return el('div', {},
            el('div', { class: 'd-flex flex-wrap gap-2 mb-3' }, tab('receive', 'Nhận đủ thiết bị'), tab('exception', 'Báo mất / thiếu thiết bị')),
            panels.receive, panels.exception);
    }

    /* ---------- Biên bản ngoại lệ đã lập ---------- */
    function exceptionSummary(data) {
        const kinds = { THIEU_THIET_BI: 'Thiếu thiết bị', BAO_MAT: 'Báo mất thiết bị' };
        return el('div', {},
            el('div', { class: 'alert alert-warning py-2', text: 'Hồ sơ đã có biên bản ngoại lệ nên không thể nhận đủ trên trang này. Cần quản trị viên xử lý tiếp.' }),
            table(['Thiết bị', 'Serial', 'Ngoại lệ', 'Lý do'],
                data.thietBi.filter(item => item.loaiNgoaiLe).map(item => el('tr', {},
                    deviceCell(item),
                    el('td', { text: item.serial || '—' }),
                    el('td', { text: kinds[item.loaiNgoaiLe] || item.loaiNgoaiLe }),
                    el('td', { text: item.lyDoNgoaiLe || '—' })))));
    }

    /* ---------- Bước 2: kiểm tra sau khi nhận ---------- */
    function inspectionForm(data) {
        const box = message();
        const fields = data.thietBi.map(item => {
            const result = el('select', { class: 'form-select form-select-sm', 'aria-label': 'Kết quả kiểm tra của ' + item.ten },
                el('option', { value: '', text: 'Chọn kết quả' }),
                el('option', { value: 'DAT', text: 'Đạt', selected: item.ketQua === 'DAT' }),
                el('option', { value: 'CO_VAN_DE', text: 'Có vấn đề', selected: item.ketQua === 'CO_VAN_DE' || item.coHuHong }));
            const damaged = el('input', { type: 'checkbox', class: 'form-check-input', checked: item.coHuHong, 'aria-label': 'Có hư hỏng: ' + item.ten });
            const missing = el('input', { type: 'checkbox', class: 'form-check-input', checked: item.thieuPhuKien, 'aria-label': 'Thiếu phụ kiện: ' + item.ten });
            // Máy có hư hỏng hoặc thiếu phụ kiện thì không thể "Đạt"
            const sync = () => { if (damaged.checked || missing.checked) result.value = 'CO_VAN_DE'; };
            damaged.addEventListener('change', sync);
            missing.addEventListener('change', sync);
            return {
                item, result, damaged, missing,
                condition: conditionSelect('Tình trạng của ' + item.ten, item.tinhTrangNhan || ''),
                accessory: choiceSelect('Tình trạng phụ kiện của ' + item.ten, GOI_Y.phuKien, item.tinhTrangPhuKien || '', '-- Chọn --', 'form-select form-select-sm')
            };
        });

        const button = el('button', { type: 'button', class: 'btn btn-primary', text: data.bienBan.kiemTraLucUtc ? 'Cập nhật kết quả kiểm tra' : 'Lưu kết quả kiểm tra' });
        button.addEventListener('click', () => {
            if (fields.some(f => !f.condition.value.trim())) return showMessage(box, 'Vui lòng chọn tình trạng cho tất cả thiết bị.', false);
            if (fields.some(f => !f.result.value)) return showMessage(box, 'Vui lòng chọn kết quả kiểm tra cho tất cả thiết bị.', false);
            const conflict = fields.find(f => f.result.value === 'DAT' && (f.damaged.checked || f.missing.checked));
            if (conflict) return showMessage(box, `${conflict.item.maThietBi} có hư hỏng hoặc thiếu phụ kiện nên không thể chọn Đạt.`, false);
            const noAccessory = fields.find(f => f.missing.checked && !f.accessory.value.trim());
            if (noAccessory) return showMessage(box, `Vui lòng chọn phụ kiện còn thiếu của ${noAccessory.item.maThietBi}.`, false);

            const payload = {
                thietBi: fields.map(f => ({
                    maChiTietHopDong: f.item.maChiTiet,
                    tinhTrang: f.condition.value.trim(),
                    coHuHong: f.damaged.checked,
                    thieuPhuKien: f.missing.checked,
                    ketQua: f.result.value,
                    tinhTrangPhuKien: f.accessory.value.trim() || null
                })),
                kiemTraLucUtcDaXem: data.bienBan.kiemTraLucUtc
            };
            const body = { ...payload, operationId: operationFor('kiem-tra', payload) };
            submit(button, box, 'Lưu kết quả kiểm tra? Máy đạt sẽ về Sẵn sàng, máy có vấn đề sẽ chuyển sang Bảo trì.',
                () => send(`api/hop-dong/${encodeURIComponent(data.id)}/nhan-lai/kiem-tra`, 'PUT', body),
                'Đã lưu kết quả kiểm tra. Nếu có hư hỏng, hãy lập phiếu phạt trước khi quyết toán.');
        });

        return el('div', {},
            el('h3', { class: 'sl-workflow-subtitle', text: 'Kiểm tra thiết bị' }),
            table(['Thiết bị', 'Tình trạng *', 'Hư hỏng', 'Thiếu phụ kiện', 'Phụ kiện', 'Kết quả'],
                fields.map(f => el('tr', {},
                    deviceCell(f.item),
                    el('td', {}, f.condition),
                    el('td', {}, f.damaged),
                    el('td', {}, f.missing),
                    el('td', {}, f.accessory),
                    el('td', {}, f.result)))),
            el('div', { class: 'sl-workflow-actions mt-3' }, button),
            box);
    }

    /* ---------- Sửa giờ thực nhận trước khi chốt quyết toán ---------- */
    function timeForm(data) {
        const box = message();
        const time = el('input', { type: 'datetime-local', class: 'form-control', id: 'return-fix-time', max: toInputValue(new Date()) });
        const reason = choiceSelect('Lý do sửa', GOI_Y.lyDoGhiNhanMuon, '', '-- Chọn lý do --', 'form-select', 'return-fix-reason');
        const button = el('button', { type: 'button', class: 'btn btn-outline-primary', text: 'Lưu giờ thực nhận' });
        button.addEventListener('click', () => {
            if (!time.value || !reason.value.trim()) return showMessage(box, 'Vui lòng nhập giờ thực nhận mới và chọn lý do.', false);
            if (new Date(time.value) > new Date()) return showMessage(box, 'Giờ thực nhận không được ở tương lai.', false);
            const payload = { thucNhanLucDaXem: data.bienBan.thucNhanLuc, thucNhanLuc: time.value + ':00', lyDo: reason.value.trim() };
            const body = { ...payload, operationId: operationFor('thoi-gian', payload) };
            submit(button, box, 'Sửa giờ thực nhận? Việc này có thể làm thay đổi phí trả trễ.',
                () => send(`api/hop-dong/${encodeURIComponent(data.id)}/nhan-lai/thoi-gian`, 'PUT', body),
                'Đã cập nhật giờ thực nhận.');
        });
        return el('details', { class: 'mt-4' },
            el('summary', { text: 'Sửa giờ thực nhận' }),
            el('div', { class: 'row g-2 mt-1' },
                el('div', { class: 'col-md-5' }, el('label', { class: 'form-label', htmlFor: 'return-fix-time', text: 'Giờ thực nhận mới' }), time),
                el('div', { class: 'col-md-7' }, el('label', { class: 'form-label', htmlFor: 'return-fix-reason', text: 'Lý do sửa' }), reason)),
            el('div', { class: 'sl-workflow-actions mt-2' }, button),
            box);
    }

    function receiptSummary(data) {
        const b = data.bienBan;
        const lines = [
            ['Thực nhận lúc', showTime(b.thucNhanLuc)],
            ['Kiểm tra', b.kiemTraLucUtc ? 'Đã kiểm tra' : 'Chưa kiểm tra']
        ];
        if (b.lyDoGhiNhanMuon) lines.push(['Lý do ghi nhận muộn', b.lyDoGhiNhanMuon]);
        if (b.thucNhanLucTruocSua) lines.push(['Giờ trước khi sửa', showTime(b.thucNhanLucTruocSua)]);
        if (b.lyDoSuaThucNhan) lines.push(['Lý do sửa giờ', b.lyDoSuaThucNhan]);
        return el('dl', { class: 'row mb-3' }, lines.map(([term, value]) => [
            el('dt', { class: 'col-sm-4', text: term }),
            el('dd', { class: 'col-sm-8 mb-1', text: value })
        ]));
    }

    function resultSummary(data) {
        const names = { DAT: 'Đạt', CO_VAN_DE: 'Có vấn đề', CHUA_KIEM_TRA: 'Chưa kiểm tra' };
        return table(['Thiết bị', 'Tình trạng', 'Hư hỏng', 'Thiếu phụ kiện', 'Kết quả'],
            data.thietBi.map(item => el('tr', {},
                deviceCell(item),
                el('td', { text: item.tinhTrangNhan || '—' }),
                el('td', { text: item.coHuHong ? 'Có' : 'Không' }),
                el('td', { text: item.thieuPhuKien ? (item.tinhTrangPhuKien || 'Có') : 'Không' }),
                el('td', { text: names[item.ketQua] || item.ketQua || '—' }))));
    }

    function content(data) {
        const hasException = data.thietBi.some(item => item.loaiNgoaiLe);
        if (hasException) return exceptionSummary(data);

        if (data.trangThai === 'DANG_THUE') {
            if (data.bienBan) return el('p', { class: 'muted mb-0', text: 'Hồ sơ đã có biên bản nhận trả. Vui lòng tải lại trang hoặc liên hệ quản trị viên.' });
            return receiveStep(data);
        }
        if (data.trangThai === 'CHO_HOAN_TRA' && data.bienBan && data.bienBan.thucNhanLuc) {
            if (data.daChot) {
                return el('div', {}, receiptSummary(data),
                    el('div', { class: 'alert alert-info py-2', text: 'Đã chốt quyết toán nên không thể sửa kết quả nhận trả.' }),
                    resultSummary(data));
            }
            return el('div', {}, receiptSummary(data), inspectionForm(data), timeForm(data));
        }
        if (data.bienBan && data.bienBan.thucNhanLuc) {
            return el('div', {}, receiptSummary(data), resultSummary(data));
        }
        return el('p', { class: 'muted mb-0', text: 'Chỉ nhận trả được khi hợp đồng đang ở trạng thái Đang thuê.' });
    }

    function render(data) {
        root.replaceChildren(heading('Thao tác nhận trả', 'bi-clipboard-check'), content(data));
    }

    render(JSON.parse(source.textContent));

    // Thông báo kết quả của thao tác vừa làm, hiện ở đúng tab đã thao tác
    const done = sessionStorage.getItem('contractActionDone');
    if (done) {
        sessionStorage.removeItem('contractActionDone');
        const { text } = JSON.parse(done);
        // Kết quả thao tác hiện ở giữa màn hình
        window.slAlert ? window.slAlert(text, 'success') : null;
    }

    // render cho phép dựng lại form với dữ liệu khác; các hàm còn lại dùng chung với contract-actions.js
    window.SnapLeaseReturn = { render, el, conditionSelect, choiceSelect, GOI_Y, send, submit, message, showMessage, table, deviceCell, operationFor };
})();
