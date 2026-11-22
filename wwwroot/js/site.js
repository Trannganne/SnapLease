document.addEventListener('DOMContentLoaded',()=>{const path=location.pathname.toLowerCase();document.querySelectorAll('.sidebar nav a').forEach(a=>{const href=(a.getAttribute('href')||'').toLowerCase();if(href!=='/'&&path.startsWith(href))a.classList.add('active');else if(path==='/home'||path==='/home/index') document.querySelector('.sidebar nav a')?.classList.add('active');});});

// Ảnh thiết bị lưu link ngoài có thể không tải được: dùng ảnh thay thế thay vì biểu tượng ảnh vỡ.
(function () {
    const fallback = '/images/device1.png';
    function useFallback(img) {
        // Ảnh bằng chứng (biên bản, hư hỏng) không được thay bằng ảnh khác dù tải lỗi
        if (img.hasAttribute('data-no-fallback')) return;
        if (img.dataset.fallbackApplied || img.getAttribute('src') === fallback) return;
        img.dataset.fallbackApplied = '1';
        img.src = fallback;
    }
    document.addEventListener('error', function (e) {
        if (e.target && e.target.tagName === 'IMG') useFallback(e.target);
    }, true);
    // Ảnh đã lỗi trước khi file này chạy
    document.addEventListener('DOMContentLoaded', function () {
        document.querySelectorAll('img').forEach(function (img) {
            if (img.complete && img.naturalWidth === 0 && img.getAttribute('src')) useFallback(img);
        });
    });
})();
