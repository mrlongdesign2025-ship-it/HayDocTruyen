/// Chạy trong trang trước mã của trang: chặn tự mở tab, link quảng cáo và lớp phủ gây bấm nhầm.
///
/// Trang gọi về app qua `hdtLink(href, rõ ràng)` khi người dùng bấm link sang web khác,
/// và `hdtBlocked()` mỗi khi chặn được một thứ.
const adGuardScript = r'''
(function () {
  if (window.__hdtGuard) return;
  Object.defineProperty(window, '__hdtGuard', { value: true });
  var top = window.top === window.self;
  var off = false;
  var MARK = 'data-hdt-an';
  var two = { com: 1, net: 1, org: 1, edu: 1, gov: 1, co: 1, ac: 1, info: 1 };
  function site(h) {
    var p = (h || '').toLowerCase().replace(/\.$/, '').split('.');
    var n = p.length > 2 && p[p.length - 1].length === 2 && two[p[p.length - 2]] ? 3 : 2;
    return p.slice(-n).join('.');
  }
  function same(h) {
    var a = site(h), b = site(location.hostname);
    if (a === b) return true;
    var x = a.split('.')[0], y = b.split('.')[0];
    return x.length > 4 && x === y;
  }
  // Trang tìm kiếm: mọi kết quả đều là link sang web khác, để nguyên.
  var search = /(^|\.)(google|bing|duckduckgo|baidu|yahoo|coccoc|sogou|so)\.[a-z.]+$/.test(location.hostname);
  function url(s) { try { return new URL(s, document.baseURI); } catch (e) { return null; } }
  function outside(u) { return !!u && /^https?:$/.test(u.protocol) && !same(u.hostname); }
  function tell(name, a, b) {
    var w = window.flutter_inappwebview;
    if (w && w.callHandler) w.callHandler(name, a, b);
  }
  function blocked() { tell('hdtBlocked'); }

  var tapped = 0;
  window.addEventListener('click', function (e) { if (e.isTrusted) tapped = Date.now(); }, true);

  // Tab mới: chỉ mở khi người dùng vừa bấm và vẫn ở trong cùng trang; còn lại trả về một cửa sổ giả.
  var realOpen = window.open;
  window.open = function (s) {
    if (off || search) return realOpen.apply(window, arguments);
    var u = url(s || 'about:blank');
    if (top && u && /^https?:$/.test(u.protocol) && same(u.hostname) && Date.now() - tapped < 1000) {
      location.href = u.href;
      return window;
    }
    blocked();
    var fake = { closed: false, opener: null, name: '', focus: function () {}, blur: function () {}, close: function () { fake.closed = true; },
      postMessage: function () {}, addEventListener: function () {}, moveTo: function () {}, resizeTo: function () {},
      document: { write: function () {}, writeln: function () {}, open: function () {}, close: function () {} },
      location: { href: 'about:blank', replace: function () {}, assign: function () {} } };
    return fake;
  };
  var realClick = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (!off && !search && outside(url(this.href))) { blocked(); return; }
    return realClick.call(this);
  };

  // Thông báo đẩy của web chỉ để gửi quảng cáo.
  try { if (window.Notification) Notification.requestPermission = function () { return Promise.resolve('denied'); }; } catch (e) {}

  function positioned(el) {
    for (var x = el; x && x !== document.body && x !== document.documentElement; x = x.parentElement) {
      var p = getComputedStyle(x);
      if (p.position === 'fixed' || p.position === 'sticky' || (p.position === 'absolute' && +p.zIndex >= 10)) return x;
    }
    return null;
  }
  function words(el) { return (el.innerText || '').replace(/\s+/g, ' ').trim(); }
  function clear(el) {
    var c = getComputedStyle(el);
    if (+c.opacity < 0.06) return true;
    if (words(el) || el.querySelector('img,video,canvas,svg,input,button,select,textarea,iframe')) return false;
    var m = c.backgroundColor.match(/[\d.]+/g) || [];
    return c.backgroundImage === 'none' && (m.length === 4 ? +m[3] < 0.06 : c.backgroundColor === 'transparent');
  }
  var human = /(^|\.)(challenges\.cloudflare\.com|google\.com|recaptcha\.net|hcaptcha\.com|gstatic\.com|youtube\.com|youtube-nocookie\.com|facebook\.com)$/;
  function hide(el) {
    el.setAttribute(MARK, '');
    blocked();
    [document.documentElement, document.body].forEach(function (b) {
      if (b && getComputedStyle(b).overflowY === 'hidden') b.style.setProperty('overflow', 'auto', 'important');
    });
  }
  // Lớp nổi chỉ chứa link/khung của web khác, hoặc tàng hình mà che trang, thì ẩn.
  function judge(el) {
    if (el.hasAttribute(MARK)) return;
    var r = el.getBoundingClientRect(), W = innerWidth, H = innerHeight;
    var part = Math.max(0, Math.min(r.right, W) - Math.max(r.left, 0)) * Math.max(0, Math.min(r.bottom, H) - Math.max(r.top, 0)) / (W * H);
    if (part <= 0) return;
    if (part > 0.25 && clear(el) && getComputedStyle(el).pointerEvents !== 'none') return hide(el);
    var out = 0, own = 0, form = el.querySelector('input:not([type=hidden]),textarea,select');
    var links = el.tagName === 'A' ? [el] : el.querySelectorAll('a[href]');
    for (var i = 0; i < links.length; i++) {
      var u = url(links[i].getAttribute('href'));
      if (!u || !/^https?:$/.test(u.protocol) || u.href.split('#')[0] === location.href.split('#')[0]) continue;
      outside(u) ? out++ : own++;
    }
    var f = el.tagName === 'IFRAME' ? [el] : el.querySelectorAll('iframe');
    for (var k = 0; k < f.length; k++) {
      var v = url(f[k].getAttribute('src') || '');
      if (v && human.test(v.hostname)) return;
      if (outside(v)) out++;
    }
    if (out && !own && !form && words(el).length < 300) hide(el);
  }
  function sweep() {
    if (off || search || !document.body) return;
    var seen = [];
    for (var i = 1; i < 10; i += 2) for (var j = 1; j < 14; j += 2) {
      var at = document.elementsFromPoint(innerWidth * i / 10, innerHeight * j / 14);
      for (var k = 0; k < at.length && k < 6; k++) {
        var p = positioned(at[k]);
        if (p && seen.indexOf(p) < 0) { seen.push(p); judge(p); }
      }
    }
  }
  var wait = 0;
  function later() { if (!wait) wait = setTimeout(function () { wait = 0; sweep(); }, 500); }

  function style(id, css) {
    var s = document.getElementById(id);
    if (!s) {
      s = document.createElement('style');
      s.id = id;
      (document.head || document.documentElement).appendChild(s);
    }
    if (s.textContent !== css) s.textContent = css;
  }
  window.__hdtCss = function (list) {
    if (off) return;
    style('hdt-css', list.map(function (s) { return s + '{display:none!important}'; }).join('\n'));
    later();
  };
  window.__hdtOff = function () {
    off = true;
    ['hdt-css', 'hdt-mark'].forEach(function (i) { var s = document.getElementById(i); if (s) s.remove(); });
  };
  if (!top) return;

  window.addEventListener('click', function (e) {
    if (off || search || !e.isTrusted) return;
    var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
    if (!a) return;
    var u = url(a.getAttribute('href'));
    if (!outside(u)) return;
    e.preventDefault();
    e.stopImmediatePropagation();
    // Link có chữ, nằm trong bài: người dùng bấm có chủ ý. Ảnh hoặc lớp nổi sang web khác: coi là quảng cáo.
    tell('hdtLink', u.href, words(a).length > 1 && !positioned(a) && !clear(a));
  }, true);

  function start() {
    style('hdt-mark', '[' + MARK + ']{display:none!important}');
    sweep();
    [600, 1500, 3000, 6000].forEach(function (t) { setTimeout(sweep, t); });
    new MutationObserver(later).observe(document.documentElement, { childList: true, subtree: true });
    window.addEventListener('scroll', later, { passive: true });
  }
  document.readyState === 'loading' ? document.addEventListener('DOMContentLoaded', start) : start();
})();
''';
