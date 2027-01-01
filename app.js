// Phần quanh app: mở như app thật, chạy không cần mạng, giữ dữ liệu.
(() => {
  const say = (text) => {
    const p = document.querySelector('#cho p');
    if (p) p.textContent = text;
  };

  const load = () => {
    const s = document.createElement('script');
    s.src = 'flutter_bootstrap.js';
    s.onerror = () => say('Không mở được app. Kiểm tra mạng rồi mở lại.');
    document.body.append(s);
  };

  const start = () => {
    // Tủ truyện chỉ được mở ở một cửa sổ: hai cửa sổ cùng ghi sẽ làm hỏng dữ liệu.
    if (navigator.locks) {
      navigator.locks.request('haydoctruyen', { ifAvailable: true }, (lock) => {
        if (lock) {
          load();
          return new Promise(() => {}); // giữ tới khi đóng cửa sổ
        }
        say('HayDocTruyen đang mở ở một cửa sổ khác. Đóng cửa sổ đó, app sẽ tự mở ở đây.');
        navigator.locks.request('haydoctruyen', () => {
          location.reload();
        });
      });
    } else {
      load();
    }

    if ('serviceWorker' in navigator) {
      const keep = () => navigator.serviceWorker.register('sw.js').catch((e) => console.warn('Chưa chạy được khi mất mạng:', e));
      if (document.readyState === 'complete') keep();
      else window.addEventListener('load', keep);
    }

    // Xin trình duyệt không tự dọn truyện khi máy thiếu chỗ.
    navigator.storage?.persist?.().catch(() => {});
  };

  // iPad giữ dữ liệu của tab Safari và của app trên màn hình chính ở hai nơi riêng. Nhập truyện trong tab
  // rồi mở app sẽ thấy tủ trống, nên trong tab chỉ chỉ cách cài.
  const pad = /iPad|iPhone/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1);
  const app = navigator.standalone === true || matchMedia('(display-mode: standalone), (display-mode: fullscreen)').matches;
  if (!pad || app) return start();

  const wait = document.getElementById('cho'), box = document.getElementById('cai');
  wait.hidden = true;
  box.hidden = false;
  document.getElementById('van-mo').onclick = () => {
    box.remove();
    wait.hidden = false;
    start();
  };
})();
