/*
 * Các thao tác của chi tiết hợp đồng: phân bổ máy, bàn giao, xác nhận cọc tiền mặt, ảnh biên bản.
 * Backend quyết định mọi quy tắc và phân quyền; file này chỉ dựng form theo đúng trạng thái hồ sơ.
 */
(() => {
    'use strict';

    const page = document.getElementById('contract-page');
    const source = document.getElementById('return-workflow-data');
    const ui = window.SnapLeaseReturn;
    if (!page || !source || !ui) return;

    const { el, conditionSelect, choiceSelect, GOI_Y, send, submit, message, showMessage, table, deviceCell, operationFor } = ui;
    const data = JSON.parse(source.textContent);
    const contractPath = suffix => `api/hop-dong/${encodeURIComponent(data.id)}${suffix}`;
    const money = value => Number(value || 0).toLocaleString('vi-VN') + ' đ';

    /* ---------- Phân bổ thiết bị (hợp đồng đã ký) ---------- */
    async function renderAllocate() {
        const root = document.getElementById('contract-allocate');
        if (!root || data.trangThai !== 'DA_KY' || data.thietBi.length) return;

        const box = message();
        root.replaceChildren(el('p', { class: 'muted', text: 'Đang tải danh sách thiết bị sẵn sàng...' }));

        let devices;
        try {
            const response = await fetch(page.dataset.fetch + '?path=' + encodeURIComponent('api/thiet-bi'));
            if (!response.ok) throw new Error();
            devices = await response.json();
        } catch {
            root.replaceChildren(el('div', { class: 'alert alert-danger py-2', role: 'alert', text: 'Không tải được danh sách thiết bị. Vui lòng tải lại trang.' }));
            return;
        }

        // Ưu tiên máy sẵn sàng; chỉ khi dòng máy thiếu máy sẵn sàng mới cho chọn máy dự phòng
        const groups = data.canPhanBo.map(line => {
            const sameBranchModel = devices.filter(d => d.maCuaHang === data.maCuaHang && d.maDongMay === line.maDongMay);
            // Máy đủ 3 lần cho thuê phải bảo trì trước, không cho chọn
            const due = sameBranchModel.filter(d => (data.denHanBaoTri || []).includes(d.maThietBi) && ['SAN_SANG', 'DU_PHONG'].includes(d.trangThai));
            const sameModel = sameBranchModel.filter(d => !due.includes(d));
            const ready = sameModel.filter(d => d.trangThai === 'SAN_SANG');
            const reserves = ready.length < line.soLuong ? sameModel.filter(d => d.trangThai === 'DU_PHONG') : [];
            const usable = [...ready, ...reserves];
            const options = usable.map(d => ({
                id: d.maThietBi,
                serial: d.soSerial,
                reserve: d.trangThai === 'DU_PHONG',
                line,
                input: el('input', { type: 'checkbox', class: 'form-check-input', 'aria-label': `Chọn máy serial ${d.soSerial}` })
            }));
            const shortage = usable.length < line.soLuong;
            return {
                line, options,
                notes: [
                    due.length ? el('p', { class: 'small muted mb-1', text: `${due.map(d => d.maThietBi).join(', ')} đã đủ 3 lần cho thuê, cần bảo trì trước khi phân bổ.` }) : null,
                    reserves.length && !shortage ? el('p', { class: 'small muted mb-1', text: `${line.tenDongMay}: không đủ máy sẵn sàng nên có thể dùng máy dự phòng.` }) : null,
                    shortage ? el('div', { class: 'alert alert-warning py-2 mb-1', role: 'alert', text: `${line.tenDongMay}: chỉ còn ${usable.length}/${line.soLuong} máy sẵn sàng hoặc dự phòng tại chi nhánh. Cần đổi lịch hoặc đổi dòng máy.` }) : null
                ]
            };
        });

        const allOptions = groups.flatMap(g => g.options);
        const priceOf = line => Number(line.donGiaNgay || 0);
        const dayMoney = line => money(Math.round(priceOf(line)));

        const rows = allOptions.map(o => {
            const row = el('tr', {},
                el('td', {}, o.input),
                el('td', {}, el('a', { href: `/ThietBi/Details/${encodeURIComponent(o.id)}`, target: '_blank', rel: 'noopener', text: o.serial })),
                el('td', { text: o.line.tenDongMay }),
                el('td', {}, el('span', { class: 'sl-alloc-chip' + (o.reserve ? ' is-reserve' : ''), text: o.reserve ? 'Dự phòng' : 'Sẵn sàng' })),
                el('td', { text: data.tenCuaHang || '—' }),
                el('td', { class: 'text-end text-nowrap', text: dayMoney(o.line) }));
            o.row = row;
            return row;
        });

        const selectAll = el('input', { type: 'checkbox', class: 'form-check-input', 'aria-label': 'Chọn đủ số máy cần phân bổ' });
        const needed = groups.reduce((total, g) => total + g.line.soLuong, 0);
        const selectable = groups.reduce((total, g) => total + Math.min(g.line.soLuong, g.options.length), 0);

        const countTitle = el('span');
        const chosen = el('div');
        const summary = el('div', { class: 'sl-alloc-summary' });
        const button = el('button', { type: 'button', class: 'btn btn-primary w-100 mt-3', text: 'Phân bổ thiết bị' });

        const summaryRow = (label, value, css = '') => el('div', { class: css }, el('span', { text: label }), el('span', { text: value }));

        function refresh() {
            const selected = allOptions.filter(o => o.input.checked);

            // Đã chọn đủ của dòng máy nào thì khóa các máy còn lại của dòng đó
            groups.forEach(g => {
                const full = g.options.filter(o => o.input.checked).length >= g.line.soLuong;
                g.options.forEach(o => {
                    o.input.disabled = full && !o.input.checked;
                    o.row.classList.toggle('is-selected', o.input.checked);
                    o.row.classList.toggle('is-locked', o.input.disabled);
                });
            });
            selectAll.checked = selected.length > 0 && selected.length === selectable;
            selectAll.indeterminate = selected.length > 0 && selected.length < selectable;

            countTitle.textContent = `Thiết bị đã chọn (${selected.length}/${needed})`;
            chosen.replaceChildren(...(selected.length
                ? selected.map(o => {
                    const remove = el('button', { type: 'button', class: 'sl-alloc-remove', title: `Bỏ chọn ${o.serial}`, 'aria-label': `Bỏ chọn máy serial ${o.serial}` },
                        el('i', { class: 'bi bi-trash' }));
                    remove.addEventListener('click', () => { o.input.checked = false; refresh(); });
                    return el('div', { class: 'sl-alloc-item' },
                        o.line.anh ? el('img', { src: o.line.anh, alt: o.line.tenDongMay, loading: 'lazy' }) : null,
                        el('div', { class: 'sl-alloc-item-body' },
                            el('strong', { text: o.line.tenDongMay }),
                            el('small', { text: `Serial: ${o.serial}` }),
                            el('span', { text: `${dayMoney(o.line)}/ngày` })),
                        remove);
                })
                : [el('p', { class: 'sl-alloc-empty mb-0', text: 'Chưa chọn thiết bị nào.' })]));

            const days = Number(data.soNgayThue || 1);
            const perDay = selected.reduce((total, o) => total + priceOf(o.line), 0);
            summary.replaceChildren(
                summaryRow('Số thiết bị', String(selected.length)),
                summaryRow('Đơn giá (tạm tính)', money(Math.round(perDay))),
                summaryRow('Thời gian thuê', `${days} ngày`),
                summaryRow('Thành tiền ước tính', money(Math.round(perDay * days)), 'is-total'));
        }

        allOptions.forEach(o => o.input.addEventListener('change', refresh));
        selectAll.addEventListener('change', () => {
            const fill = allOptions.filter(o => o.input.checked).length < selectable;
            groups.forEach(g => {
                const missing = fill ? g.line.soLuong - g.options.filter(o => o.input.checked).length : 0;
                if (!fill) g.options.forEach(o => { o.input.checked = false; });
                g.options.filter(o => !o.input.checked).slice(0, Math.max(0, missing)).forEach(o => { o.input.checked = true; });
            });
            refresh();
        });

        button.addEventListener('click', () => {
            const wrong = groups.find(g => g.options.filter(o => o.input.checked).length !== g.line.soLuong);
            if (wrong) return showMessage(box, `${wrong.line.tenDongMay} cần chọn đúng ${wrong.line.soLuong} máy.`, false);
            const selected = groups.flatMap(g => g.options.filter(o => o.input.checked));
            const maThietBi = selected.map(o => o.id);
            const reserves = selected.filter(o => o.reserve).map(o => o.id);
            const setStatus = (id, trangThai) => send(`api/thiet-bi/${encodeURIComponent(id)}/trang-thai`, 'PUT', { trangThai });
            const question = reserves.length
                ? `Phân bổ ${maThietBi.join(', ')} cho hợp đồng này? Máy dự phòng ${reserves.join(', ')} sẽ được đưa vào sử dụng.`
                : `Phân bổ ${maThietBi.join(', ')} cho hợp đồng này?`;
            submit(button, box, question, async () => {
                // Backend chỉ phân bổ máy SAN_SANG nên phải đưa máy dự phòng về sẵn sàng trước; lỗi thì trả lại như cũ
                const moved = [];
                try {
                    for (const id of reserves) {
                        await setStatus(id, 'SAN_SANG');
                        moved.push(id);
                    }
                    await send(contractPath('/thiet-bi'), 'PUT', { maThietBi });
                } catch (error) {
                    await Promise.allSettled(moved.map(id => setStatus(id, 'DU_PHONG')));
                    throw error;
                }
            }, 'Đã phân bổ thiết bị. Hợp đồng chuyển sang chờ bàn giao.', 'equipment');
        });

        refresh();

        const headers = [selectAll, 'Serial', 'Dòng máy', 'Tình trạng', 'Chi nhánh', 'Giá thuê/ngày'];
        const listTable = el('div', { class: 'table-responsive' },
            el('table', { class: 'table sl-workflow-table sl-alloc-table align-middle mb-0' },
                el('thead', {}, el('tr', {}, headers.map((h, i) => typeof h === 'string'
                    ? el('th', { scope: 'col', class: i === 5 ? 'text-end' : '', text: h })
                    : el('th', { scope: 'col' }, h)))),
                el('tbody', {}, rows.length
                    ? rows
                    : el('tr', {}, el('td', { colSpan: 6, class: 'text-center text-muted py-4', text: 'Không có thiết bị sẵn sàng phù hợp.' })))));

        root.replaceChildren(el('div', { class: 'sl-alloc' },
            el('section', { class: 'sl-alloc-card' },
                el('h3', {}, el('i', { class: 'bi bi-stack' }), 'Danh sách thiết bị sẵn sàng'),
                el('p', { class: 'sl-alloc-need', text: 'Cần chọn: ' + data.canPhanBo.map(l => `${l.tenDongMay} × ${l.soLuong}`).join(', ') + '. Hệ thống kiểm tra lại chi nhánh và lịch trùng khi lưu.' }),
                groups.map(g => g.notes),
                listTable),
            el('aside', { class: 'sl-alloc-card' },
                el('h3', {}, el('i', { class: 'bi bi-cart3' }), countTitle),
                chosen,
                summary,
                button,
                box)));

        // Bảng "chưa có thiết bị" bên dưới thừa khi đang hiện danh sách để chọn
        root.nextElementSibling?.setAttribute('hidden', '');
    }

    /* ---------- Bàn giao thiết bị ---------- */
    function renderHandover() {
        const root = document.getElementById('contract-handover-form');
        const button = document.getElementById('contract-handover');
        if (!root || !button || data.trangThai !== 'CHO_BAN_GIAO' || !data.thietBi.length) return;

        const box = message();
        const fields = data.thietBi.map(item => ({
            item,
            condition: conditionSelect('Tình trạng khi giao của ' + item.ten),
            checks: (item.kiemTra || []).map(text => ({
                text,
                input: el('input', { type: 'checkbox', class: 'contract-check-before' })
            }))
        }));
        root.replaceChildren(
            table(['Thiết bị', 'Serial', 'Tình trạng khi giao *'], fields.map(f => [
                el('tr', { class: 'sl-handover-device' },
                    deviceCell(f.item),
                    el('td', { text: f.item.serial || '—' }),
                    el('td', {}, f.condition)),
                el('tr', { class: 'sl-handover-checks' },
                    el('td', { colSpan: 3 },
                        el('div', { class: 'sl-check-grid' }, f.checks.map(c =>
                            el('label', { class: 'sl-check-item' }, c.input, el('span', { text: c.text }))))))
            ])),
            box);

        button.addEventListener('click', () => {
            const unchecked = fields.filter(f => f.checks.some(c => !c.input.checked));
            if (unchecked.length) {
                const names = unchecked.map(f => `${f.item.ten} (${f.item.maThietBi})`).join(', ');
                return showMessage(box, `Vui lòng kiểm tra đủ các mục của: ${names}.`, false);
            }
            if (fields.some(f => !f.condition.value.trim())) {
                return showMessage(box, 'Vui lòng chọn tình trạng khi giao cho tất cả thiết bị.', false);
            }
            const body = { thietBi: fields.map(f => ({ maChiTietHopDong: f.item.maChiTiet, tinhTrang: f.condition.value.trim() })) };
            submit(button, box, 'Xác nhận đã bàn giao tất cả thiết bị cho khách?',
                () => send(contractPath('/ban-giao'), 'POST', body),
                'Đã bàn giao thiết bị. Hợp đồng chuyển sang đang thuê.', 'equipment');
        });
    }

    /* ---------- Xác nhận đã nhận cọc tiền mặt ---------- */
    function renderDeposit() {
        const root = document.getElementById('contract-payment-actions');
        if (!root) return;

        const pending = data.thanhToan.filter(p => p.loai === 'TIEN_COC' && p.trangThai === 'CHO_THANH_TOAN');
        const cash = pending.filter(p => p.phuongThuc === 'TIEN_MAT');
        const nodes = [];

        cash.forEach(payment => {
            const box = message();
            // Hợp đồng đã hủy không thu cọc nữa: chỉ đóng khoản khách chưa nộp
            if (data.trangThai === 'DA_HUY') {
                const close = el('button', { type: 'button', class: 'btn btn-outline-secondary btn-sm mt-2', text: 'Đóng khoản cọc chưa nộp' });
                close.addEventListener('click', () => submit(close, box, `Đóng khoản cọc ${money(payment.soTien)} vì khách chưa nộp tiền?`,
                    () => send(`api/thanh-toan/${encodeURIComponent(payment.ma)}/xac-nhan`, 'POST', { thanhCong: false }),
                    'Đã đóng khoản cọc chưa nộp.', 'payment'));
                nodes.push(el('div', { class: 'alert alert-warning py-2' },
                    el('strong', { class: 'd-block', text: `Khoản cọc tiền mặt chưa nộp: ${money(payment.soTien)}` }), close, box));
                return;
            }
            const id = 'deposit-received-' + payment.ma;
            const received = el('input', { type: 'checkbox', class: 'form-check-input', id });
            const button = el('button', { type: 'button', class: 'btn btn-success btn-sm mt-2', text: 'Xác nhận đã nhận tiền cọc' });
            button.addEventListener('click', () => {
                if (!received.checked) return showMessage(box, 'Vui lòng xác nhận đã nhận đủ tiền mặt.', false);
                submit(button, box, `Xác nhận đã nhận ${money(payment.soTien)} tiền cọc?`,
                    () => send(`api/thanh-toan/${encodeURIComponent(payment.ma)}/xac-nhan`, 'POST', { thanhCong: true }),
                    'Đã xác nhận nhận tiền cọc.', 'payment');
            });
            nodes.push(el('div', { class: 'alert alert-warning py-2' },
                el('strong', { text: `Cọc tiền mặt chờ xác nhận: ${money(payment.soTien)}` }),
                el('div', { class: 'form-check mt-1' }, received,
                    el('label', { class: 'form-check-label', htmlFor: id, text: 'Tôi đã nhận đủ tiền mặt và kiểm tra số tiền' })),
                button, box));
        });

        if (pending.length > cash.length) {
            nodes.push(el('p', { class: 'muted', text: 'Khoản cọc không dùng tiền mặt sẽ được xác nhận theo kết quả từ cổng thanh toán.' }));
        }
        root.replaceChildren(...nodes);
    }

    /* ---------- Phiếu phạt ngay trong tab Hoàn trả ---------- */
    const penaltyKinds = { HU_HONG: 'Hư hỏng', THIEU_PHU_KIEN: 'Thiếu phụ kiện', TRA_TRE: 'Trả trễ', KHAC: 'Khác' };
    const penaltyStates = { CHO_XAC_NHAN: 'Chờ xác nhận', DA_XAC_NHAN: 'Đã xác nhận', DA_THANH_TOAN: 'Đã thanh toán', HUY: 'Đã hủy' };

    function renderPenalties() {
        const root = document.getElementById('contract-penalties');
        if (!root) return;

        const box = message();
        const deviceOf = id => data.thietBi.find(x => x.maChiTiet === id);
        const act = (penalty, action, label, cssClass, question, done) => {
            const button = el('button', { type: 'button', class: 'btn btn-sm ' + cssClass, text: label });
            button.addEventListener('click', () => submit(button, box, question,
                () => send(`api/phieu-phat/${encodeURIComponent(penalty.ma)}/${action}`, 'PUT', {}), done, 'return'));
            return button;
        };

        const rows = data.phieuPhat.map(p => {
            const open = p.trangThai === 'CHO_XAC_NHAN' && !data.daChot && p.loai !== 'TRA_TRE';
            // Sau khi đã có biên bản nhận trả, chỉ Admin được xác nhận khoản bồi thường
            const canConfirm = data.isAdmin || !data.bienBan;
            return el('tr', {},
                el('td', { text: penaltyKinds[p.loai] || p.loai }),
                el('td', { text: deviceOf(p.maChiTiet)?.maThietBi || '—' }),
                el('td', { text: p.moTa }),
                el('td', { class: 'text-end text-nowrap', text: money(p.soTien) }),
                el('td', { text: penaltyStates[p.trangThai] || p.trangThai }),
                el('td', { class: 'text-nowrap' }, open ? [
                    canConfirm
                        ? act(p, 'xac-nhan', 'Xác nhận', 'btn-outline-primary me-1', `Xác nhận phiếu phạt ${money(p.soTien)}?`, 'Đã xác nhận phiếu phạt.')
                        : el('small', { class: 'muted me-2', text: 'Chờ Admin duyệt' }),
                    act(p, 'huy', 'Hủy', 'btn-outline-danger', 'Hủy phiếu phạt này?', 'Đã hủy phiếu phạt.')
                ] : null));
        });

        const list = rows.length
            ? table(['Loại', 'Thiết bị', 'Mô tả', 'Số tiền', 'Trạng thái', 'Thao tác'], rows)
            : el('p', { class: 'muted', text: 'Chưa có phiếu phạt.' });

        if (data.daChot || !data.thietBi.length) {
            root.replaceChildren(list, data.daChot ? el('p', { class: 'muted mb-0', text: 'Đã chốt quyết toán nên không thể thêm phiếu phạt.' }) : box);
            return;
        }

        const device = el('select', { class: 'form-select', id: 'penalty-device' },
            data.thietBi.map(item => el('option', { value: item.maChiTiet, text: `${item.maThietBi} · ${item.serial}` })));
        // Không có loại "Khác" vì phiếu loại này làm hợp đồng không chốt được quyết toán
        const kind = el('select', { class: 'form-select', id: 'penalty-kind' },
            ['HU_HONG', 'THIEU_PHU_KIEN'].map(k => el('option', { value: k, text: penaltyKinds[k] })));
        const amount = el('input', { type: 'number', class: 'form-control', id: 'penalty-amount', min: '0', step: '1000' });
        // Mô tả không bắt buộc: chọn trong gợi ý theo loại vi phạm, bỏ trống thì ghi theo tên loại vi phạm
        const note = choiceSelect('Mô tả vi phạm', GOI_Y.moTaViPham.HU_HONG, '', '-- Không bắt buộc --', 'form-select', 'penalty-note');
        kind.addEventListener('change', () => (document.getElementById('penalty-note') || note).replaceWith(
            choiceSelect('Mô tả vi phạm', GOI_Y.moTaViPham[kind.value] || [], '', '-- Không bắt buộc --', 'form-select', 'penalty-note')));
        const add = el('button', { type: 'button', class: 'btn btn-primary btn-sm', text: 'Lưu phiếu phạt' });
        const field = (label, input, col) => el('div', { class: col },
            el('label', { class: 'form-label', htmlFor: input.id, text: label }), input);

        add.addEventListener('click', () => {
            const soTien = Number(amount.value);
            if (amount.value === '' || !(soTien >= 0)) return showMessage(box, 'Vui lòng nhập số tiền phạt.', false);
            // 0 đ là kết luận miễn bồi thường: quyết toán cần một phiếu được duyệt cho máy đã ghi nhận hỏng hoặc thiếu phụ kiện
            const selected = deviceOf(device.value);
            const daGhiNhan = kind.value === 'HU_HONG' ? selected?.coHuHong : selected?.thieuPhuKien;
            if (soTien === 0 && !daGhiNhan) return showMessage(box, 'Số tiền phải lớn hơn 0. Chỉ nhập 0 đ để miễn bồi thường cho máy đã kiểm tra và ghi nhận đúng lỗi này.', false);
            const moTa = document.getElementById('penalty-note')?.value.trim() || penaltyKinds[kind.value] || kind.value;
            const body = { maChiTietHopDong: device.value, loaiViPham: kind.value, soTien, moTa };
            const question = soTien === 0 ? `Ghi nhận miễn bồi thường (0 đ) cho ${selected.maThietBi}?` : `Lập phiếu phạt ${money(soTien)}?`;
            submit(add, box, question, () => send('api/phieu-phat', 'POST', body), 'Đã lập phiếu phạt.', 'return');
        });

        root.replaceChildren(list,
            el('details', { class: 'mt-2' },
                el('summary', { class: 'fw-semibold', text: 'Thêm phiếu phạt' }),
                el('div', { class: 'row g-2 mt-1' },
                    field('Thiết bị', device, 'col-md-6'),
                    field('Loại vi phạm', kind, 'col-md-3'),
                    field('Số tiền (đ)', amount, 'col-md-3'),
                    field('Mô tả (không bắt buộc)', note, 'col-12')),
                el('div', { class: 'mt-2' }, add),
                data.bienBan ? el('p', { class: 'small muted mt-2 mb-0', text: 'Sau khi nhận trả, phiếu phải khớp kết quả kiểm tra (đã đánh dấu hư hỏng hoặc thiếu phụ kiện).' }) : null),
            box);
    }

    /* ---------- Quyết toán và hoàn cọc ---------- */
    const row = (label, value, css = '') => el('div', { class: 'sl-settlement-row ' + css },
        el('span', { text: label }), el('span', { class: 'amount', text: value }));

    function settlementSummary(s) {
        const sum = kind => s.nghiaVu.filter(c => c.loai === kind).reduce((total, c) => total + Number(c.soTien || 0), 0);
        // Mỗi phiếu gia hạn có hiệu lực là một dòng riêng và được trừ khi bù trừ cọc
        const extensions = s.nghiaVu.filter(c => c.loai === 'PHI_GIA_HAN' && Number(c.soTien || 0) > 0);
        const extensionPaid = (s.nguonThu || []).filter(p => p.loaiThanhToan === 'PHI_GIA_HAN')
            .reduce((total, p) => total + Number(p.soTien || 0), 0);
        const extensionDue = Math.max(0, sum('PHI_GIA_HAN') - extensionPaid);
        return el('div', { class: 'sl-settlement-grid' },
            el('div', { class: 'sl-settlement-box' },
                el('h3', { text: 'Tổng hợp chi phí' }),
                row('Tiền thuê', money(sum('TIEN_THUE'))),
                extensions.length
                    ? extensions.map(c => row(`Phiếu gia hạn ${c.nguonId}`, money(c.soTien)))
                    : row('Phí gia hạn', money(0)),
                row('Phí trả trễ', money(sum('TRA_TRE'))),
                row('Bồi thường', money(sum('BOI_THUONG'))),
                row('Tổng phải thanh toán', money(s.tongNghiaVu), 'total')),
            el('div', { class: 'sl-settlement-box' },
                el('h3', { text: 'Bù trừ tiền cọc' }),
                row('Tiền thuê, phí đã thu', money(s.thuePhiDaThu)),
                row('Tiền cọc đã thu', money(s.cocDaThu)),
                extensionDue > 0 ? row('Phí gia hạn phải trừ', '-' + money(extensionDue)) : null,
                row('Khấu trừ từ cọc', money(s.cocKhauTru)),
                row('Đã ghi nhận hoàn', money(s.daGhiHoan), 'total')));
    }

    function refundActions(s, root) {
        const nodes = [];
        const payments = s.thanhToan || [];
        const refundLabels = { HOAN_COC: 'hoàn cọc', HOAN_TIEN_THUE: 'hoàn tiền thuê' };

        // Khoản hoàn đã lập, chờ nhân viên xác nhận đã trả tiền cho khách
        payments.filter(p => p.loaiThanhToan?.startsWith('HOAN_') && p.trangThai === 'CHO_THANH_TOAN').forEach(p => {
            const box = message();
            const button = el('button', { type: 'button', class: 'btn btn-success btn-sm', text: 'Xác nhận đã hoàn tiền' });
            button.addEventListener('click', () => {
                const body = { operationId: operationFor('xac-nhan-hoan-' + p.maThanhToan, {}) };
                submit(button, box, `Xác nhận đã trả ${money(p.soTien)} cho khách?`,
                    () => send(`api/thanh-toan/${encodeURIComponent(p.maThanhToan)}/xac-nhan-hoan`, 'PUT', body),
                    'Đã xác nhận hoàn tiền. Chờ khách xác nhận đã nhận.', 'payment');
            });
            nodes.push(el('div', { class: 'alert alert-warning py-2' },
                el('div', { class: 'mb-2', text: `Khoản ${refundLabels[p.loaiThanhToan] || 'hoàn'} ${money(p.soTien)} (${p.phuongThuc === 'TIEN_MAT' ? 'tiền mặt' : 'chuyển khoản'}) chờ thực hiện` }),
                button, box));
        });

        payments.filter(p => p.loaiThanhToan?.startsWith('HOAN_') && p.trangThai === 'DA_HOAN' && !p.khachNhanHoanLucUtc).forEach(p => {
            nodes.push(el('p', { class: 'muted', text: `Đã hoàn ${money(p.soTien)}, chờ khách xác nhận đã nhận tiền trên ứng dụng.` }));
        });

        // Lập giao dịch cho phần chưa hoàn: chỉ khi khách không còn phải trả thêm
        const conPhaiThu = Number(s.conPhaiThu || 0);
        const hoanCoc = Number(s.tienHoanCoc || 0);
        const hoanKhac = Number(s.tongDuocHoan || 0) - hoanCoc;
        const needed = [['HOAN_COC', hoanCoc], ['HOAN_TIEN_THUE', hoanKhac]].filter(([type, amount]) =>
            amount > 0 && !payments.some(p => p.loaiThanhToan === type && p.trangThai !== 'THAT_BAI'));

        if (conPhaiThu <= 0 && needed.length && !s.duLieuCanDoiSoat) {
            needed.forEach(([type, amount]) => {
                const box = message();
                const id = 'refund-method-' + type;
                const method = el('select', { class: 'form-select', id },
                    el('option', { value: 'TIEN_MAT', text: 'Tiền mặt' }),
                    el('option', { value: 'CHUYEN_KHOAN', text: 'Chuyển khoản' }));
                const button = el('button', { type: 'button', class: 'btn btn-primary w-100 mt-2', text: `Lập giao dịch ${refundLabels[type]} ${money(amount)}` });
                button.addEventListener('click', () => {
                    const payload = { maBamQuyetToan: s.maBamQuyetToan, phuongThuc: method.value, loaiThanhToan: type };
                    const body = { ...payload, operationId: operationFor('hoan-coc', payload) };
                    submit(button, box, `Lập giao dịch ${refundLabels[type]} ${money(amount)}?`,
                        () => send(contractPath('/hoan-coc'), 'POST', body), 'Đã lập giao dịch hoàn. Hãy xác nhận sau khi trả tiền cho khách.', 'payment');
                });
                nodes.push(el('div', { class: 'mt-3' },
                    el('label', { class: 'form-label', htmlFor: id, text: `Phương thức ${refundLabels[type]}` }),
                    method, button, box));
            });
        }
        root.append(...nodes);
    }

    async function renderSettlement() {
        const root = document.getElementById('contract-settlement');
        // Hợp đồng đã hủy: trang đã hiện đối soát hủy (phí hủy), không có quyết toán
        if (!root || root.dataset.cancelled === '1') return;
        if (!['CHO_HOAN_TRA', 'HOAN_THANH'].includes(data.trangThai)) {
            root.replaceChildren(el('p', { class: 'muted mb-0', text: 'Quyết toán thực hiện sau khi đã nhận lại đủ thiết bị.' }));
            return;
        }

        root.replaceChildren(el('p', { class: 'muted', text: 'Đang tải bảng quyết toán...' }));
        let s;
        try {
            const response = await fetch(page.dataset.fetch + '?path=' + encodeURIComponent(contractPath('/quyet-toan')));
            if (!response.ok) throw new Error();
            s = await response.json();
        } catch {
            root.replaceChildren(el('div', { class: 'alert alert-danger py-2', role: 'alert', text: 'Không tải được bảng quyết toán. Vui lòng tải lại trang.' }));
            return;
        }

        const draft = s.trangThaiQuyetToan !== 'DA_CHOT';
        const blockers = s.lyDoChan || [];
        const conPhaiThu = Number(s.conPhaiThu || 0);
        const duocHoan = Number(s.tongDuocHoan || 0);

        root.replaceChildren(
            el('p', { class: 'small muted', text: draft ? 'Số liệu dự kiến, chưa chốt.' : 'Đã chốt quyết toán.' }),
            settlementSummary(s),
            conPhaiThu > 0
                ? el('div', { class: 'sl-settlement-result collect', text: `Khách cần thanh toán thêm: ${money(conPhaiThu)}${draft ? '' : '. Khoản này khách chỉ trả được qua VNPAY trên ứng dụng; cửa hàng không ghi nhận tiền mặt tại quầy.'}` })
                : el('div', { class: 'sl-settlement-result refund', text: `Số tiền hoàn cho khách: ${money(duocHoan)}` }));

        if (blockers.length) {
            root.append(el('div', { class: 'alert alert-warning py-2 mt-3 mb-0' },
                el('strong', { text: draft ? 'Chưa thể chốt quyết toán:' : 'Cần xử lý:' }),
                el('ul', { class: 'mb-0 ps-3' }, blockers.map(text => el('li', {
                    text: text.replace('HU_HONG', 'hư hỏng').replace('THIEU_PHU_KIEN', 'thiếu phụ kiện')
                })))));
        }

        // Nhân viên không hủy được phụ lục đang chờ: chờ xử lý thì duyệt/từ chối, chờ ký thì khách ký hoặc tự hết hạn
        (data.giaHanCho || []).forEach(p => root.append(el('p', { class: 'small muted mt-2 mb-0',
            text: p.trangThai === 'CHO_XAC_NHAN'
                ? `Phụ lục ${p.ma} chờ duyệt: xử lý ở tab Gia hạn${p.han ? `, tự hết hạn lúc ${p.han}` : ''}.`
                : `Phụ lục ${p.ma} đang chờ khách ký${p.han ? `; nếu khách không ký sẽ tự hết hạn lúc ${p.han}` : ''}, sau đó chốt được quyết toán.` })));

        if (draft) {
            const box = message();
            const button = el('button', { type: 'button', class: 'btn btn-primary mt-3', text: 'Chốt quyết toán', disabled: blockers.length > 0 });
            button.addEventListener('click', () => {
                const body = { operationId: operationFor('chot', {}) };
                submit(button, box, 'Chốt quyết toán? Sau khi chốt không thể sửa kết quả nhận trả hay phiếu phạt.',
                    () => send(contractPath('/quyet-toan/chot'), 'POST', body), 'Đã chốt quyết toán.', 'payment');
            });
            root.append(button, box);
            return;
        }

        refundActions(s, root);
    }

    /* ---------- Ảnh biên bản theo từng thiết bị ---------- */
    const photoNames = { BAN_GIAO: 'Bàn giao', NHAN_LAI: 'Nhận lại', HU_HONG: 'Hư hỏng' };

    function deletePhotoButton(photo, device, root, box) {
        const label = `Xóa ảnh ${photoNames[photo.loai]} của ${device?.maThietBi || 'thiết bị'}`;
        const button = el('button', { type: 'button', class: 'sl-photo-delete', title: label, 'aria-label': label },
            el('i', { class: 'bi bi-trash' }));
        button.addEventListener('click', () => {
            const token = page.querySelector('input[name="__RequestVerificationToken"]').value;
            submit(button, box, `${label}? Ảnh sẽ không còn trong biên bản.`, async () => {
                const form = new FormData();
                form.append('__RequestVerificationToken', token);
                form.append('ma', photo.ma);
                const response = await fetch(page.dataset.deletePhoto, { method: 'POST', body: form });
                if (response.ok) return;
                let error = null;
                try { error = (await response.json()).loi; } catch { error = null; }
                throw new Error(error || 'Không xóa được ảnh. Vui lòng thử lại.');
            }, 'Đã xóa ảnh biên bản.', root.closest('[data-panel]')?.dataset.panel || 'overview');
        });
        return button;
    }

    // Ảnh biên bản chia theo từng thiết bị: mỗi máy có ảnh và nút tải riêng.
    // Trước đây dùng chung một ô chọn thiết bị (mặc định máy đầu tiên) nên dễ gắn ảnh máy ảnh vào thẻ nhớ.
    function renderPhotos(root, index) {
        const kinds = root.dataset.photoUpload.split(',');
        const photos = data.anh.filter(p => kinds.includes(p.loai));
        const deleteBox = message();
        const panel = root.closest('[data-panel]')?.dataset.panel || 'overview';
        const tile = (p, device) => el('div', { class: 'sl-photo-tile' },
            el('a', { href: p.url, target: '_blank', rel: 'noopener', title: `${photoNames[p.loai]} · ${device?.maThietBi || ''}${p.moTa ? ' · ' + p.moTa : ''}` },
                el('img', { src: p.url, alt: `Ảnh ${photoNames[p.loai]} của ${device?.maThietBi || 'thiết bị'}`, loading: 'lazy', 'data-no-fallback': 'true', style: 'width:84px;height:84px;object-fit:cover;border-radius:8px' })),
            kinds.length > 1 ? el('small', { class: 'd-block text-center muted', text: photoNames[p.loai] }) : null,
            p.coTheXoa ? deletePhotoButton(p, device, root, deleteBox) : null);

        if (!data.thietBi.length) {
            root.replaceChildren(
                photos.length ? el('div', { class: 'd-flex flex-wrap gap-2 mb-3' }, photos.map(p => tile(p, null))) : el('p', { class: 'muted', text: 'Chưa có ảnh biên bản.' }),
                el('p', { class: 'muted mb-0', text: 'Cần phân bổ thiết bị trước khi tải ảnh.' }));
            return;
        }

        const token = page.querySelector('input[name="__RequestVerificationToken"]').value;
        const groups = data.thietBi.map((item, i) => {
            const own = photos.filter(p => p.maChiTiet === item.maChiTiet);
            const box = message();
            const idOf = name => `photo-${index}-${i}-${name}`;
            const kind = el('select', { class: 'form-select form-select-sm', id: idOf('kind'), 'aria-label': `Loại ảnh của ${item.maThietBi}` },
                kinds.map(k => el('option', { value: k, text: photoNames[k] })));
            const file = el('input', { type: 'file', class: 'form-control form-control-sm', id: idOf('file'), accept: 'image/jpeg,image/png,image/webp', multiple: true, 'aria-label': `Chọn ảnh cho ${item.maThietBi}` });
            const note = choiceSelect('Mô tả ảnh', GOI_Y.moTaAnh, '', '-- Mô tả (không bắt buộc) --', 'form-select form-select-sm', idOf('note'));
            const button = el('button', { type: 'button', class: 'btn btn-sm btn-outline-primary', text: 'Tải ảnh lên' });

            button.addEventListener('click', () => {
                const images = [...file.files];
                if (!images.length) return showMessage(box, 'Vui lòng chọn ảnh.', false);
                if (images.length > 10) return showMessage(box, 'Chỉ tải tối đa 10 ảnh mỗi lần.', false);
                if (images.some(image => !['image/jpeg', 'image/png', 'image/webp'].includes(image.type) || image.size > 10000000)) {
                    return showMessage(box, 'Chỉ nhận ảnh JPG, PNG, WEBP không quá 10 MB.', false);
                }
                submit(button, box, `Tải ${images.length} ảnh ${photoNames[kind.value].toLowerCase()} cho ${item.ten} (${item.serial || item.maThietBi})?`, async () => {
                    for (const image of images) {
                        const form = new FormData();
                        form.append('__RequestVerificationToken', token);
                        form.append('detailId', item.maChiTiet);
                        form.append('loai', kind.value);
                        form.append('moTa', note.value.trim());
                        form.append('anh', image);
                        const response = await fetch(page.dataset.upload, { method: 'POST', body: form });
                        if (response.ok) continue;
                        let error = null;
                        try { error = (await response.json()).loi; } catch { error = null; }
                        throw new Error(error || `Không tải được ảnh ${image.name}. Vui lòng thử lại.`);
                    }
                }, `Đã tải ${images.length} ảnh cho ${item.maThietBi}.`, panel);
            });

            return el('div', { class: 'sl-photo-device border rounded-3 p-2 mb-2' },
                el('div', { class: 'd-flex justify-content-between align-items-center gap-2 mb-2' },
                    el('strong', { text: `${item.ten}` }),
                    el('small', { class: 'muted', text: `${item.maThietBi}${item.serial ? ' · ' + item.serial : ''} · ${own.length} ảnh` })),
                own.length
                    ? el('div', { class: 'd-flex flex-wrap gap-2 mb-2' }, own.map(p => tile(p, item)))
                    : el('p', { class: 'muted small mb-2', text: 'Chưa có ảnh cho thiết bị này.' }),
                el('div', { class: 'd-flex flex-wrap gap-2 align-items-center' },
                    kinds.length > 1 ? el('div', { style: 'flex:0 0 130px' }, kind) : null,
                    el('div', { style: 'flex:1 1 180px;min-width:0' }, file),
                    el('div', { style: 'flex:1 1 160px;min-width:0' }, note),
                    button),
                box);
        });

        // Ảnh gắn với chi tiết không còn trong danh sách thiết bị (nếu có) vẫn hiện để không bị mất
        const orphan = photos.filter(p => !data.thietBi.some(x => x.maChiTiet === p.maChiTiet));
        root.replaceChildren(deleteBox, ...groups,
            orphan.length ? el('div', { class: 'd-flex flex-wrap gap-2' }, orphan.map(p => tile(p, null))) : document.createTextNode(''));
    }

    /* ---------- Hủy hợp đồng và xác nhận khách không đến (trước khi bàn giao) ---------- */
    const canCuNgoaiLe = { LOI_CUA_HANG: 'Lỗi của cửa hàng', BAT_KHA_KHANG: 'Bất khả kháng (chỉ Admin)' };

    function renderCancelForm(root) {
        const box = message();
        const basis = el('select', { class: 'form-select', id: 'cancel-basis' },
            ['LOI_CUA_HANG', ...(data.isAdmin ? ['BAT_KHA_KHANG'] : [])].map(k => el('option', { value: k, text: canCuNgoaiLe[k] })));
        const reason = choiceSelect('Lý do hủy', GOI_Y.lyDoHuy, '', '-- Chọn lý do --', 'form-select', 'cancel-reason');
        const detail = choiceSelect('Diễn giải căn cứ', GOI_Y.canCuHuy, '', '-- Không bắt buộc --', 'form-select', 'cancel-detail');
        const button = el('button', { type: 'button', class: 'btn btn-danger btn-sm mt-2', text: 'Hủy hợp đồng' });
        button.addEventListener('click', () => {
            if (!reason.value.trim()) return showMessage(box, 'Vui lòng chọn lý do hủy.', false);
            // Backend cần diễn giải căn cứ; bỏ trống thì ghi theo căn cứ đã chọn
            const payload = { lyDo: reason.value.trim(), canCuNgoaiLe: basis.value, lyDoNgoaiLe: detail.value.trim() || canCuNgoaiLe[basis.value] };
            submit(button, box, 'Hủy hợp đồng này? Không thể hoàn tác. Khách được hoàn đầy đủ khoản đã trả.',
                () => send(contractPath('/huy-truc-tiep'), 'POST', { ...payload, operationId: operationFor('huy', payload) }),
                'Đã hủy hợp đồng. Hãy xử lý khoản hoàn ở tab Thanh toán.', 'payment');
        });
        const field = (label, input) => el('div', { class: 'mb-2' }, el('label', { class: 'form-label', htmlFor: input.id, text: label }), input);
        root.append(el('details', { class: 'mb-3' },
            el('summary', { class: 'fw-semibold', text: 'Hủy hợp đồng do cửa hàng hoặc bất khả kháng' }),
            el('p', { class: 'small muted mt-2', text: 'Nhân viên chỉ hủy được khi có căn cứ ngoại lệ và không khấu trừ cọc. Khách tự hủy thì thao tác trên ứng dụng.' }),
            field('Căn cứ', basis), field('Lý do hủy', reason), field('Diễn giải căn cứ (không bắt buộc)', detail), button, box));
    }

    // Giờ phục vụ cấu hình ở backend; không đọc được thì để backend tự kiểm tra khi lưu
    async function branchHours() {
        try {
            const path = `api/cua-hang/${encodeURIComponent(data.maCuaHang)}/lich-lam-viec`;
            const response = await fetch(page.dataset.fetch + '?path=' + encodeURIComponent(path));
            if (!response.ok) return null;
            const day = (await response.json()).tuan?.[0];
            return day ? { open: day.gioMoCua.slice(0, 5), close: day.gioDongCua.slice(0, 5) } : null;
        } catch {
            return null;
        }
    }

    async function renderNoShowForm(root, inStore) {
        let current = null;
        try {
            const response = await fetch(page.dataset.fetch + '?path=' + encodeURIComponent(contractPath('/xac-minh-khong-den')));
            if (!response.ok) throw new Error();
            current = await response.json();
        } catch {
            root.append(el('p', { class: 'small text-danger', text: 'Không tải được hồ sơ xác minh khách không đến.' }));
            return;
        }
        const hours = await branchHours();
        const clock = date => `${String(date.getHours()).padStart(2, '0')}:${String(date.getMinutes()).padStart(2, '0')}`;
        const outside = date => hours && (clock(date) < hours.open || clock(date) >= hours.close);
        const appointment = new Date(data.gioHen);
        const appointmentOutside = outside(appointment);
        const outsideNote = appointmentOutside
            ? el('div', { class: 'alert alert-warning py-2 small', text: `Giờ hẹn ${clock(appointment)} nằm ngoài giờ phục vụ ${hours.open}–${hours.close} nên hệ thống không hủy hợp đồng này theo diện khách không đến. ` +
                (inStore
                    ? 'Hợp đồng thanh toán tại cửa hàng cũng không hủy được bằng căn cứ ngoại lệ, cần Admin và bộ phận kỹ thuật xử lý riêng.'
                    : 'Chỉ còn cách hủy do lỗi cửa hàng hoặc bất khả kháng nếu đúng căn cứ, khi đó khách được hoàn đủ và không bị đền.') })
            : null;
        const box = message();
        const check = (id, label) => {
            const input = el('input', { type: 'checkbox', class: 'form-check-input', id });
            return { input, node: el('div', { class: 'form-check' }, input, el('label', { class: 'form-check-label', htmlFor: id, text: label })) };
        };
        const noNewAppointment = check('noshow-no-appointment', 'Không có lịch hẹn mới');
        const ready = check('noshow-ready', 'Cửa hàng đã sẵn sàng bàn giao');
        const notCame = check('noshow-not-came', 'Khách chưa đến nhận');
        const contacted = check('noshow-contacted', 'Đã thử liên hệ khách');
        const dispute = check('noshow-dispute', 'Khách có tranh chấp');
        const exception = check('noshow-exception', 'Đề nghị xử lý ngoại lệ');
        const time = el('input', { type: 'datetime-local', class: 'form-control', id: 'noshow-time' });
        const channel = choiceSelect('Kênh liên hệ', GOI_Y.kenhLienHe, '', '-- Chọn kênh --', 'form-select', 'noshow-channel');
        const result = choiceSelect('Kết quả liên hệ', GOI_Y.ketQuaLienHe, '', '-- Chọn kết quả --', 'form-select', 'noshow-result');
        const note = choiceSelect('Ghi chú', GOI_Y.ghiChuKhongDen, '', '-- Không bắt buộc --', 'form-select', 'noshow-note');
        const button = el('button', { type: 'button', class: 'btn btn-warning btn-sm mt-2', text: 'Lưu xác minh khách không đến' });
        const field = (label, input, col) => el('div', { class: col }, el('label', { class: 'form-label', htmlFor: input.id, text: label }), input);

        // Các lý do khiến backend chỉ lưu xác minh mà không hủy hợp đồng
        const blockers = () => [
            !noNewAppointment.input.checked && 'chưa chọn "Không có lịch hẹn mới"',
            !ready.input.checked && 'chưa chọn "Cửa hàng đã sẵn sàng bàn giao"',
            !notCame.input.checked && 'chưa chọn "Khách chưa đến nhận"',
            !contacted.input.checked && 'chưa chọn "Đã thử liên hệ khách"',
            dispute.input.checked && 'khách có tranh chấp',
            exception.input.checked && 'đang đề nghị xử lý ngoại lệ',
            appointmentOutside && `giờ hẹn ${clock(appointment)} nằm ngoài giờ phục vụ ${hours.open}–${hours.close}`,
            outside(new Date()) && `hiện đang ngoài giờ phục vụ ${hours.open}–${hours.close}`
        ].filter(Boolean);

        button.addEventListener('click', () => {
            if (!time.value || !channel.value.trim() || !result.value.trim()) {
                return showMessage(box, 'Vui lòng nhập thời điểm liên hệ, chọn kênh liên hệ và kết quả.', false);
            }
            const contactAt = new Date(time.value);
            if (contactAt > new Date()) return showMessage(box, 'Thời điểm liên hệ không được ở tương lai.', false);
            const payload = {
                gioHenDaXacNhan: data.gioHen, khongCoLichHenMoi: noNewAppointment.input.checked, cuaHangSanSang: ready.input.checked,
                khachChuaDen: notCame.input.checked, daThuLienHe: contacted.input.checked, lienHeLucUtc: contactAt.toISOString(),
                kenhLienHe: channel.value.trim(), ketQuaLienHe: result.value.trim(), ghiChu: note.value.trim() || result.value.trim(),
                coTranhChap: dispute.input.checked, deNghiNgoaiLe: exception.input.checked, phienBanXacMinhDaXem: current.phienBanXacMinh
            };
            const reasons = blockers();
            const question = reasons.length
                ? `Hợp đồng sẽ CHƯA bị hủy vì: ${reasons.join('; ')}. Vẫn lưu thông tin xác minh?`
                : 'Lưu xác minh? Hợp đồng sẽ bị hủy và khấu trừ cọc theo chính sách.';
            submit(button, box, question, async () => {
                const saved = await send(contractPath('/xac-nhan-khong-den'), 'POST', { ...payload, operationId: operationFor('khong-den', payload) });
                // Dùng phiên bản mới nhất để lần lưu tiếp theo không bị báo hồ sơ đã thay đổi
                if (saved && 'phienBanXacMinh' in saved) current.phienBanXacMinh = saved.phienBanXacMinh;
                if (!saved?.daHuy) throw new Error('Đã lưu xác minh nhưng hợp đồng chưa bị hủy' + (reasons.length ? `: ${reasons.join('; ')}.` : `. ${saved?.lyDoChan || ''}`));
            }, 'Đã xác nhận khách không đến và hủy hợp đồng.', 'payment');
        });

        root.append(el('details', { class: 'mb-0', open: true },
            el('summary', { class: 'fw-semibold', text: 'Xác nhận khách không đến nhận máy' }),
            el('p', { class: 'small muted mt-2', text: 'Đã quá giờ hẹn hơn 2 giờ. Hợp đồng chỉ bị hủy khi đủ 4 điều kiện đầu, không có tranh chấp, không đề nghị ngoại lệ, và cả giờ hẹn lẫn lúc xác minh đều trong giờ phục vụ.' }),
            outsideNote,
            current.xacMinh ? el('p', { class: 'small', text: `Lần xác minh trước: ${current.xacMinh.ketQuaLienHe || ''} (${current.xacMinh.kenhLienHe || ''})` }) : null,
            noNewAppointment.node, ready.node, notCame.node, contacted.node, dispute.node, exception.node,
            el('div', { class: 'row g-2 mt-1' },
                field('Thời điểm liên hệ', time, 'col-md-6'), field('Kênh liên hệ', channel, 'col-md-6'),
                field('Kết quả liên hệ', result, 'col-12'), field('Ghi chú (không bắt buộc)', note, 'col-12')),
            button, box));
    }

    // Cùng mức với Backend: khách hủy phải đền theo thời gian còn lại đến giờ hẹn, trừ vào cọc đã thu
    function cancelPenaltyNote(inStore) {
        if (inStore) {
            return el('div', { class: 'alert alert-warning py-2', text: 'Khách chọn thanh toán tại cửa hàng nên hợp đồng không được hủy. Nếu khách không đến, xác minh khách không đến sau giờ hẹn 2 giờ.' });
        }
        const paid = data.thanhToan.filter(p => p.loai === 'TIEN_COC' && p.trangThai === 'THANH_CONG')
            .reduce((total, p) => total + Number(p.soTien || 0), 0);
        const hours = (new Date(data.gioHen) - new Date()) / 3600000;
        const rate = hours >= 48 ? 0 : hours >= 24 ? 0.3 : 1;
        return el('div', { class: 'alert alert-secondary py-2' },
            el('strong', { class: 'd-block mb-1', text: 'Khách hủy phải đền tiền' }),
            el('div', { class: 'small', text: 'Trước giờ hẹn từ 48 giờ: 0%. Từ 24 đến dưới 48 giờ: 30%. Dưới 24 giờ: 100% tiền cọc đã thu.' }),
            el('div', { class: 'small fw-semibold', text: `Nếu khách hủy lúc này: đền ${Math.round(rate * 100)}%, tức ${money(paid * rate)}.` }));
    }

    function renderCancelActions() {
        const root = document.getElementById('contract-cancel');
        if (!root || !['DA_KY', 'CHO_BAN_GIAO'].includes(data.trangThai) || data.thietBi.some(x => x.daGiao)) return;
        root.hidden = false;
        const body = el('div');
        root.append(el('h2', { text: 'Hủy hợp đồng, khách không đến' }), body);
        // Cọc tại cửa hàng không được hủy; khách không đến thì xử lý bằng xác minh không đến
        const inStore = data.thanhToan.some(p => p.phuongThuc === 'TIEN_MAT' && ['TIEN_COC', 'TIEN_THUE'].includes(p.loai) && p.trangThai !== 'THAT_BAI');
        body.append(cancelPenaltyNote(inStore));
        if (!inStore) renderCancelForm(body);
        if (data.quaGioHen) renderNoShowForm(body, inStore);
    }

    /* ---------- Hợp đồng đã hủy: hồ sơ đối soát và các khoản hoàn ---------- */
    async function renderCancelled() {
        const root = document.getElementById('contract-payment-actions');
        if (!root || data.trangThai !== 'DA_HUY') return;
        let result = null;
        try {
            const response = await fetch(page.dataset.fetch + '?path=' + encodeURIComponent(contractPath('/huy-truoc-ban-giao')));
            if (!response.ok) throw new Error();
            result = await response.json();
        } catch {
            root.append(el('div', { class: 'alert alert-danger py-2', text: 'Không tải được hồ sơ hủy. Vui lòng tải lại trang.' }));
            return;
        }
        const d = result.doiSoatHuy;
        const nodes = [];
        if (d) {
            const lines = [['Lý do hủy', d.lyDoHuy], ['Căn cứ ngoại lệ', canCuNgoaiLe[d.canCuNgoaiLeHuy] || 'Không'], ['Tỷ lệ đền', Math.round(Number(d.tyLeKhauTruHuy || 0) * 100) + '%'],
                ['Tiền cọc đã thu', money(d.tienCocDaThuKhiHuy)], ['Khách đền (trừ vào cọc)', money(d.tienKhauTruHuy)], ['Hoàn cọc', money(d.tienCocPhaiHoanKhiHuy)], ['Hoàn tiền thuê', money(d.tienThuePhaiHoanKhiHuy)]];
            nodes.push(el('div', { class: 'alert alert-secondary py-2' },
                el('strong', { class: 'd-block mb-1', text: 'Hồ sơ hủy hợp đồng' }),
                lines.map(([label, value]) => el('div', { class: 'small', text: `${label}: ${value ?? '—'}` })),
                // Tiền đền trừ vào cọc đã thu: chưa nộp cọc thì không có khoản nào để trừ
                Number(d.tyLeKhauTruHuy || 0) > 0 && Number(d.tienCocDaThuKhiHuy || 0) === 0
                    ? el('div', { class: 'small fw-semibold mt-1', text: 'Khách chưa nộp cọc nên không có tiền để trừ.' })
                    : null));
            const box = message();
            const again = el('button', { type: 'button', class: 'btn btn-outline-primary btn-sm mb-3', text: 'Đối soát lại khoản hoàn' });
            again.addEventListener('click', () => submit(again, box, 'Tính lại số tiền hoàn theo các khoản đã thu?',
                () => send(contractPath('/doi-soat-huy'), 'POST', {}), 'Đã đối soát lại hồ sơ hủy.', 'payment'));
            nodes.push(again, box);
        }
        (result.hoanTien || []).forEach(p => {
            if (p.trangThai === 'CHO_THANH_TOAN') {
                const box = message();
                const button = el('button', { type: 'button', class: 'btn btn-success btn-sm', text: 'Xác nhận đã hoàn tiền' });
                button.addEventListener('click', () => submit(button, box, `Xác nhận đã trả ${money(p.soTien)} cho khách?`,
                    () => send(`api/thanh-toan/${encodeURIComponent(p.maThanhToan)}/xac-nhan-hoan-huy`, 'PUT', { operationId: operationFor('hoan-huy-' + p.maThanhToan, {}) }),
                    'Đã xác nhận hoàn tiền. Chờ khách xác nhận đã nhận.', 'payment'));
                nodes.push(el('div', { class: 'alert alert-warning py-2' },
                    el('div', { class: 'mb-2', text: `Khoản hoàn ${money(p.soTien)} (${p.phuongThuc === 'TIEN_MAT' ? 'tiền mặt' : 'chuyển khoản'}) chờ thực hiện` }), button, box));
            } else if (p.trangThai === 'DA_HOAN') {
                nodes.push(el('p', { class: 'muted', text: `Đã hoàn ${money(p.soTien)}${p.khachXacNhanNhanHoanLucUtc ? ', khách đã xác nhận.' : ', chờ khách xác nhận trên ứng dụng.'}` }));
            }
        });
        root.append(...nodes);
    }

    /* ---------- Hoàn phần khách trả dư qua VNPAY ---------- */
    function renderExcessRefund() {
        const root = document.getElementById('contract-payment-actions');
        if (!root || data.trangThai === 'DA_HUY') return;
        const nodes = [];
        if (Number(data.thuThua || 0) > 0) {
            const box = message();
            const method = el('select', { class: 'form-select', id: 'excess-method' },
                el('option', { value: 'CHUYEN_KHOAN', text: 'Chuyển khoản' }), el('option', { value: 'TIEN_MAT', text: 'Tiền mặt' }));
            const button = el('button', { type: 'button', class: 'btn btn-primary btn-sm mt-2', text: `Lập khoản hoàn thu thừa ${money(data.thuThua)}` });
            button.addEventListener('click', () => {
                const payload = { phuongThuc: method.value };
                submit(button, box, `Lập khoản hoàn thu thừa ${money(data.thuThua)}?`,
                    () => send(contractPath('/hoan-thu-thua'), 'POST', { ...payload, operationId: operationFor('thu-thua', payload) }),
                    'Đã lập khoản hoàn thu thừa.', 'payment');
            });
            nodes.push(el('div', { class: 'alert alert-warning py-2' },
                el('strong', { class: 'd-block mb-2', text: `Khách đã trả dư ${money(data.thuThua)} qua VNPAY` }),
                el('label', { class: 'form-label', htmlFor: 'excess-method', text: 'Phương thức hoàn' }), method, button, box));
        }
        if (!data.daChot) data.thanhToan.filter(p => p.loai === 'HOAN_THU_THUA' && p.trangThai === 'DA_HOAN').forEach(p =>
            nodes.push(el('p', { class: 'muted', text: `Đã hoàn thu thừa ${money(p.soTien)}. Sau khi khách xác nhận đã nhận trên ứng dụng mới chốt được quyết toán.` })));
        if (!data.daChot) data.thanhToan.filter(p => p.loai === 'HOAN_THU_THUA' && p.trangThai === 'CHO_THANH_TOAN').forEach(p => {
            const box = message();
            const button = el('button', { type: 'button', class: 'btn btn-success btn-sm', text: 'Xác nhận đã hoàn tiền' });
            button.addEventListener('click', () => submit(button, box, `Xác nhận đã trả ${money(p.soTien)} cho khách?`,
                () => send(`api/thanh-toan/${encodeURIComponent(p.ma)}/xac-nhan-hoan`, 'PUT', { operationId: operationFor('hoan-thua-' + p.ma, {}) }),
                'Đã xác nhận hoàn tiền. Chờ khách xác nhận đã nhận.', 'payment'));
            nodes.push(el('div', { class: 'alert alert-warning py-2' }, el('div', { class: 'mb-2', text: `Khoản hoàn thu thừa ${money(p.soTien)} chờ thực hiện` }), button, box));
        });
        root.append(...nodes);
    }

    renderAllocate();
    renderHandover();
    renderDeposit();
    renderExcessRefund();
    renderCancelled();
    renderCancelActions();
    renderPenalties();
    renderSettlement();
    page.querySelectorAll('[data-photo-upload]').forEach(renderPhotos);
})();
