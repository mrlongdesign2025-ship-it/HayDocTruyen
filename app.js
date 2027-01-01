// Phần quanh app: chạy không cần mạng, giữ dữ liệu, giữ màn hình sáng khi nghe.
(() => {
  const say = (text) => {
    const p = document.querySelector('#cho p');
    if (p) p.textContent = text;
  };

  const start = () => {
    const s = document.createElement('script');
    s.src = 'flutter_bootstrap.js';
    s.onerror = () => say('Không mở được app. Kiểm tra mạng rồi mở lại.');
    document.body.append(s);
  };

  // Tủ truyện chỉ được mở ở một cửa sổ: hai cửa sổ cùng ghi sẽ làm hỏng dữ liệu.
  if (navigator.locks) {
    navigator.locks.request('haydoctruyen', { ifAvailable: true }, (lock) => {
      if (lock) {
        start();
        return new Promise(() => {}); // giữ tới khi đóng cửa sổ
      }
      say('HayDocTruyen đang mở ở một cửa sổ khác. Đóng cửa sổ đó, app sẽ tự mở ở đây.');
      navigator.locks.request('haydoctruyen', () => {
        location.reload();
      });
    });
  } else {
    start();
  }

  if ('serviceWorker' in navigator) {
    window.addEventListener('load', () => navigator.serviceWorker.register('sw.js').catch((e) => console.warn('Chưa chạy được khi mất mạng:', e)));
  }

  // Xin trình duyệt không tự dọn truyện khi máy thiếu chỗ.
  navigator.storage?.persist?.().catch(() => {});

  // Safari chỉ cho đọc thành tiếng sau một lần chạm có gọi bộ đọc.
  const unlock = () => {
    if (!('speechSynthesis' in window) || speechSynthesis.speaking) return;
    const u = new SpeechSynthesisUtterance(' ');
    u.volume = 0;
    speechSynthesis.speak(u);
  };
  window.addEventListener('pointerup', unlock, { once: true, capture: true });

  // Tắt màn hình là Safari ngừng đọc, nên giữ màn hình sáng trong lúc nghe.
  let awake = null, quiet = 0, asking = false;
  setInterval(async () => {
    if (!('speechSynthesis' in window) || !navigator.wakeLock) return;
    quiet = speechSynthesis.speaking ? 0 : quiet + 1;
    if (quiet > 3) {
      const w = awake;
      awake = null;
      w?.release().catch(() => {});
    } else if (!awake && !asking && speechSynthesis.speaking && document.visibilityState === 'visible') {
      asking = true;
      try {
        awake = await navigator.wakeLock.request('screen');
        awake.addEventListener('release', () => { awake = null; });
      } catch { /* máy đang tiết kiệm pin */ }
      asking = false;
    }
  }, 2000);

  // Trên iPad chưa thêm ra màn hình chính: nhắc, vì hai nơi giữ truyện riêng.
  const pad = /iPad|iPhone/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1);
  if (pad && navigator.standalone === false) {
    const box = document.createElement('div');
    box.id = 'them';
    const text = document.createElement('div');
    text.textContent = 'Bấm nút Chia sẻ của Safari, chọn "Thêm vào MH chính", rồi mở app từ biểu tượng đó trước khi nhập truyện.';
    const ok = document.createElement('button');
    ok.textContent = 'Đã hiểu';
    ok.onclick = () => box.remove();
    box.append(text, ok);
    document.body.append(box);
  }
})();
