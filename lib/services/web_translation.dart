/// JavaScript dịch chữ ngay trên trang web, giữ nguyên bố cục và liên kết.
/// `collect` trả về JSON các mẩu chữ Hán; `apply` thay chữ; `original` lấy HTML gốc.
abstract final class WebTranslation {
  static const collect = r'''
(function(){
  var T = window.__ttr = window.__ttr || {nodes: [], src: [], out: []};
  var known = new Set(T.nodes), han = /[\u3400-\u9fff]/;
  var skip = {SCRIPT:1, STYLE:1, NOSCRIPT:1, TEXTAREA:1, CODE:1, PRE:0};
  var w = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT), n, add = [];
  while ((n = w.nextNode())) {
    if (known.has(n) || !n.parentElement || skip[n.parentElement.tagName]) continue;
    if (!han.test(n.data)) continue;
    add.push(n);
  }
  var from = T.nodes.length;
  for (var i = 0; i < add.length; i++) { T.nodes.push(add[i]); T.src.push(add[i].data); T.out.push(null); }
  return JSON.stringify({from: from, items: add.map(function(x){ return x.data; })});
})()''';

  static String apply(int from, String json) =>
      '''
(function(a){
  var T = window.__ttr; if (!T) return;
  for (var i = 0; i < a.length; i++) {
    var n = T.nodes[$from + i]; if (!n || a[i] == null) continue;
    T.out[$from + i] = a[i]; n.data = a[i];
  }
})($json)''';

  static const restore = r'''
(function(){
  var T = window.__ttr; if (!T) return;
  for (var i = 0; i < T.nodes.length; i++) T.nodes[i].data = T.src[i];
  window.__ttr = null;
})()''';

  static const originalHtml = r'''
(function(){
  var T = window.__ttr;
  if (T) for (var i = 0; i < T.nodes.length; i++) T.nodes[i].data = T.src[i];
  var h = document.documentElement.outerHTML;
  if (T) for (var j = 0; j < T.nodes.length; j++) if (T.out[j] != null) T.nodes[j].data = T.out[j];
  return h;
})()''';

  /// Giữ khoảng trắng hai đầu của mẩu chữ để các từ cạnh nhau không dính liền.
  static String keepSpace(String source, String translated) {
    final a = RegExp(r'^\s*').firstMatch(source)![0]!, z = RegExp(r'\s*$').firstMatch(source)![0]!;
    return '$a${translated.trim()}${z.isEmpty ? ' ' : z}';
  }
}
