document.addEventListener("DOMContentLoaded", () => {
    const bell = document.getElementById("notificationBell");
    const dropdown = document.getElementById("notificationDropdown");
    const badge = document.getElementById("notificationBadge");
    const list = document.getElementById("notificationList");
    const close = document.getElementById("notificationClose");
    const refresh = document.getElementById("notificationRefresh");

    if (!bell || !dropdown || !badge || !list) return;

    const token = document.querySelector(
        'input[name="__RequestVerificationToken"]'
    )?.value;

    const POLL_MS = 15000;
    const TOAST_MS = 8000;
    const MAX_TOASTS = 3;
    const SEEN_KEY = "slNotificationSeen";
    const TAB_KEY = "slNotificationTab";

    // Phân loại thông báo theo mã sự kiện trước, rồi theo loại
    const CATEGORIES = [
        { key: "all", label: "Tất cả" },
        { key: "ban-giao", label: "Bàn giao" },
        { key: "nhan-tra", label: "Nhận trả" },
        { key: "hop-dong", label: "Hợp đồng" },
        { key: "thanh-toan", label: "Thanh toán" },
        { key: "gia-han", label: "Gia hạn" },
        { key: "tin-nhan", label: "Tin nhắn" },
        { key: "khac", label: "Khác" }
    ];
    function categoryOf(item) {
        const code = String(item.eventCode ?? item.EventCode ?? "");
        const type = String(item.loai ?? item.Loai ?? "");
        if (code.startsWith("STORE_HANDOVER") || code === "CONTRACT_AWAITING_HANDOVER" || type === "BAN_GIAO") return "ban-giao";
        if (code.startsWith("STORE_RETURN") || code.startsWith("RETURN_")) return "nhan-tra";
        if (type === "THANH_TOAN" || type === "HOAN_TIEN") return "thanh-toan";
        if (type === "GIA_HAN") return "gia-han";
        if (type === "TIN_NHAN") return "tin-nhan";
        if (type === "HOP_DONG") return "hop-dong";
        return "khac";
    }
    let activeTab = sessionStorage.getItem(TAB_KEY) || "all";
    let lastItems = [];
    const tabs = document.createElement("div");
    tabs.className = "sl-notification-tabs";
    tabs.setAttribute("role", "tablist");
    tabs.setAttribute("aria-label", "Phân loại thông báo");
    list.before(tabs);

    function createTextElement(tag, className, value) {
        const element = document.createElement(tag);
        element.className = className;
        element.textContent = value ?? "";
        return element;
    }

    const targetUrl = item => {
        const type = item.targetType ?? item.TargetType;
        const id = item.targetId ?? item.TargetId;
        if (type === "TIN_NHAN") return "/TinNhan"; // khách gửi tin nhắn: mở trang chat
        return type === "HOP_DONG" && id
            ? `/DonThue/Details/${encodeURIComponent(id)}`
            : null;
    };

    function showToast(title, content, url) {
        let stack = document.getElementById("notificationToasts");
        if (!stack) {
            stack = document.createElement("div");
            stack.id = "notificationToasts";
            stack.className = "sl-toast-stack";
            stack.setAttribute("role", "status");
            stack.setAttribute("aria-live", "polite");
            document.body.appendChild(stack);
        }

        const toast = document.createElement(url ? "a" : "div");
        toast.className = "sl-toast";
        if (url) toast.href = url;
        toast.append(
            createTextElement("strong", "", title),
            createTextElement("span", "", content)
        );
        stack.appendChild(toast);
        setTimeout(() => toast.remove(), TOAST_MS);
    }

    // Lưu theo phiên để chuyển trang không báo lại; lần đầu mở web chỉ ghi nhận, không báo dồn thông báo cũ
    function announceNew(items) {
        const ids = items.map(x => x.maThongBao ?? x.MaThongBao);
        const saved = sessionStorage.getItem(SEEN_KEY);
        sessionStorage.setItem(SEEN_KEY, JSON.stringify(ids));
        if (saved === null) return;

        const seen = new Set(JSON.parse(saved));
        const fresh = items.filter(x =>
            !seen.has(x.maThongBao ?? x.MaThongBao) && !(x.daDoc ?? x.DaDoc ?? false));

        fresh.slice(0, MAX_TOASTS).forEach(x => showToast(
            x.tieuDe ?? x.TieuDe ?? "Thông báo",
            x.noiDung ?? x.NoiDung ?? "",
            targetUrl(x)
        ));
        if (fresh.length > MAX_TOASTS) {
            showToast("Thông báo mới", `Còn ${fresh.length - MAX_TOASTS} thông báo mới khác.`);
        }
    }

    function renderTabs(items) {
        tabs.replaceChildren();
        CATEGORIES.forEach(cat => {
            const inCat = cat.key === "all" ? items : items.filter(x => categoryOf(x) === cat.key);
            if (cat.key !== "all" && cat.key !== activeTab && !inCat.length) return;
            const unread = inCat.filter(x => !(x.daDoc ?? x.DaDoc ?? false)).length;
            const tab = document.createElement("button");
            tab.type = "button";
            tab.className = "sl-notification-tab" + (cat.key === activeTab ? " active" : "");
            tab.setAttribute("role", "tab");
            tab.setAttribute("aria-selected", String(cat.key === activeTab));
            tab.textContent = cat.label;
            if (unread) tab.appendChild(createTextElement("span", "sl-notification-tab-count", unread > 99 ? "99+" : String(unread)));
            tab.addEventListener("click", event => {
                event.stopPropagation();
                activeTab = cat.key;
                sessionStorage.setItem(TAB_KEY, activeTab);
                renderNotifications(lastItems);
            });
            tabs.appendChild(tab);
        });
    }

    function renderNotifications(allItems) {
        lastItems = allItems;
        renderTabs(allItems);
        const items = activeTab === "all" ? allItems : allItems.filter(x => categoryOf(x) === activeTab);
        list.replaceChildren();

        if (!items.length) {
            list.appendChild(
                createTextElement(
                    "div",
                    "sl-notification-empty",
                    activeTab === "all" ? "Bạn chưa có thông báo nào." : "Không có thông báo trong mục này."
                )
            );
            return;
        }

        items.forEach(item => {
            const id = item.maThongBao ?? item.MaThongBao;
            const title = item.tieuDe ?? item.TieuDe ?? "Thông báo";
            const content = item.noiDung ?? item.NoiDung ?? "";
            const read = item.daDoc ?? item.DaDoc ?? false;
            const date = item.thoiGianGui ?? item.ThoiGianGui;

            const row = document.createElement("div");
            row.className =
                "sl-notification-item" + (read ? "" : " unread");

            const icon = createTextElement(
                "span",
                "sl-notification-icon",
                "🔔"
            );

            const body = document.createElement("div");
            body.className = "sl-notification-body";

            const titleNode = createTextElement("strong", "", title);
            const catLabel = CATEGORIES.find(x => x.key === categoryOf(item))?.label;
            if (activeTab === "all" && catLabel) {
                body.appendChild(createTextElement("span", "sl-notification-cat sl-cat-" + categoryOf(item), catLabel));
            }
            const url = targetUrl(item);

            if (url) {
                const link = document.createElement("a");
                link.href = url;
                link.className = "sl-notification-link";
                link.appendChild(titleNode);
                body.appendChild(link);
            } else {
                body.appendChild(titleNode);
            }

            body.appendChild(
                createTextElement("p", "", content)
            );

            if (date) {
                const parsedDate = new Date(date);

                if (!Number.isNaN(parsedDate.getTime())) {
                    body.appendChild(
                        createTextElement(
                            "small",
                            "",
                            parsedDate.toLocaleString("vi-VN")
                        )
                    );
                }
            }

            row.append(icon, body);

            if (!read && id) {
                const button = createTextElement(
                    "button",
                    "sl-notification-read",
                    "Đã đọc"
                );

                button.type = "button";

                button.addEventListener("click", async () => {
                    if (!token) return;

                    try {
                        const response = await fetch(
                            `/ThongBao/DanhDauDaDoc/${encodeURIComponent(id)}`,
                            {
                                method: "PUT",
                                headers: {
                                    "RequestVerificationToken": token
                                }
                            }
                        );

                        if (response.ok) {
                            await loadNotifications();
                        }
                    } catch (error) {
                        console.error("Không thể đánh dấu đã đọc", error);
                    }
                });

                row.appendChild(button);
            }

            list.appendChild(row);
        });
    }

    async function loadNotifications() {
        try {
            const response = await fetch(
                "/ThongBao/DanhSach?trang=1&kichThuocTrang=100",
                { cache: "no-store" }
            );

            if (!response.ok) {
                throw new Error(`HTTP ${response.status}`);
            }

            const data = await response.json();

            const items = data.duLieu ?? data.DuLieu ?? [];

            renderNotifications(items);
            announceNew(items);

            const unread = data.chuaDoc ?? data.ChuaDoc ?? 0;

            badge.textContent = unread > 99 ? "99+" : unread;
            badge.hidden = unread === 0;

        } catch (error) {
            console.error("Lỗi tải thông báo:", error);

            list.replaceChildren(
                createTextElement(
                    "div",
                    "sl-notification-empty",
                    "Không thể tải thông báo. Vui lòng thử lại."
                )
            );

            badge.hidden = true;
        }
    }

    function setOpen(open) {
        dropdown.hidden = !open;
        bell.setAttribute("aria-expanded", String(open));

        if (open) loadNotifications();
    }

    bell.addEventListener("click", () => {
        setOpen(dropdown.hidden);
    });

    close?.addEventListener("click", () => {
        setOpen(false);
    });

    refresh?.addEventListener("click", loadNotifications);

    document.addEventListener("click", event => {
        if (!event.target.closest(".sl-notification-wrapper")) {
            setOpen(false);
        }
    });

    document.addEventListener("keydown", event => {
        if (event.key === "Escape") setOpen(false);
    });

    loadNotifications();

    // Backend không đẩy thông báo tức thời (không có SignalR/WebSocket) nên web hỏi định kỳ.
    // Trước đây trang bị coi là "ẩn" (tab nền, cửa sổ bị che, khung xem trước) thì bỏ qua lượt hỏi
    // và chỉ cập nhật khi tải lại trang. Nay luôn hỏi: 15 giây khi đang xem, 60 giây khi trang ẩn.
    let lanCuoi = Date.now();
    const lamMoi = () => { lanCuoi = Date.now(); loadNotifications(); };
    setInterval(() => {
        if (Date.now() - lanCuoi >= (document.hidden ? 60000 : POLL_MS) - 500) lamMoi();
    }, 5000);

    // Thông báo tức thời: máy chủ web nối hub SignalR của Backend và đẩy sự kiện xuống qua Server-Sent Events.
    // Mỗi sự kiện (hiện Backend đẩy cho tin nhắn chat) làm mới chuông, số trên nút chat và trang chat ngay lập tức.
    // Mất kết nối thì EventSource tự nối lại; việc hỏi định kỳ ở trên vẫn chạy làm dự phòng.
    if (window.EventSource) {
        const nguon = new EventSource("/ThongBao/SuKien");
        nguon.onmessage = e => {
            let suKien = {};
            try { suKien = JSON.parse(e.data); } catch { }
            lamMoi();
            window.slCapNhatChat?.();
            document.dispatchEvent(new CustomEvent("sl-tuc-thoi", { detail: suKien }));
        };
        window.addEventListener("pagehide", () => nguon.close());
    }

    // Quay lại trang (đổi tab, bấm vào cửa sổ, nút Quay lại của trình duyệt) thì cập nhật ngay
    document.addEventListener("visibilitychange", () => { if (!document.hidden) lamMoi(); });
    window.addEventListener("focus", lamMoi);
    window.addEventListener("pageshow", e => { if (e.persisted) lamMoi(); });
});