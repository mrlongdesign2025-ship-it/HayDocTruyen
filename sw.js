// Giữ app chạy khi không có mạng. tool/build_pwa.dart điền phiên bản và danh sách tệp.
const APP = 'app-6b3032203d85', FONTS = 'fonts';
const FILES = ["./","app.js","assets/AssetManifest.bin","assets/AssetManifest.bin.json","assets/FontManifest.json","assets/NOTICES","assets/assets/dict/LICENSES.txt","assets/assets/dict/VOICES.txt","assets/assets/dict/quocte.tsv.gz","assets/assets/dict/zhvi.tsv.gz","assets/assets/fonts/BeVietnamPro-Bold.ttf","assets/assets/fonts/BeVietnamPro-Medium.ttf","assets/assets/fonts/BeVietnamPro-Regular.ttf","assets/assets/fonts/BeVietnamPro-SemiBold.ttf","assets/assets/fonts/Bitter.ttf","assets/assets/fonts/Lexend.ttf","assets/assets/fonts/Literata.ttf","assets/assets/fonts/Lora.ttf","assets/assets/fonts/Nunito.ttf","assets/assets/fonts/OFL-BeVietnamPro.txt","assets/assets/fonts/OFL-Bitter.txt","assets/assets/fonts/OFL-Lexend.txt","assets/assets/fonts/OFL-Literata.txt","assets/assets/fonts/OFL-Lora.txt","assets/assets/fonts/OFL-Nunito.txt","assets/assets/logo.png","assets/fonts/MaterialIcons-Regular.otf","assets/packages/cupertino_icons/assets/CupertinoIcons.ttf","assets/shaders/ink_sparkle.frag","assets/shaders/stretch_effect.frag","canvaskit/canvaskit.js","canvaskit/canvaskit.wasm","db.js","flutter.js","flutter_bootstrap.js","icons/icon-180.png","icons/icon-192.png","icons/icon-512.png","main.dart.js","manifest.json","sqlite3.wasm"];

self.addEventListener('install', (e) => {
  e.waitUntil((async () => {
    const c = await caches.open(APP);
    for (let i = 0; i < FILES.length; i += 6) {
      await c.addAll(FILES.slice(i, i + 6).map((f) => new Request(f, { cache: 'no-cache' })));
    }
    await self.skipWaiting();
  })());
});

// Tải đủ rồi mới thay bản cũ. App đang mở đã nạp xong mã nên chạy tiếp bình thường; lần mở sau là bản mới.
self.addEventListener('activate', (e) => {
  e.waitUntil((async () => {
    for (const k of await caches.keys()) {
      if (k.startsWith('app-') && k !== APP) await caches.delete(k);
    }
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', (e) => {
  const q = e.request, url = new URL(q.url);
  if (q.method !== 'GET') return;
  // Phông chữ Hán tải từng phần khi gặp chữ mới, giữ lại để lần sau không cần mạng.
  const font = url.hostname === 'fonts.gstatic.com';
  if (!font && url.origin !== location.origin) return;
  e.respondWith((async () => {
    const c = await caches.open(font ? FONTS : APP);
    const hit = await c.match(q.mode === 'navigate' ? './' : q, { ignoreSearch: true });
    if (hit) return hit;
    const r = await fetch(q);
    if (r.ok && (font || q.mode !== 'navigate')) c.put(q, r.clone()).catch(() => {});
    return r;
  })());
});
