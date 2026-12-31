"""Gộp danh sách chặn quảng cáo thành assets/adblock/rules.json.gz.
Dùng: python3 -I tool/build_adblock.py <thư mục danh sách> assets/adblock/rules.json.gz

Cần các tệp: abpvn.txt (abpvn/abpvn), easylist_adservers.txt, easylist_adservers_popup.txt,
easylist_thirdparty.txt, adult.txt, adultp.txt (easylist/easylist), china.txt (easylist/easylistchina)."""
import gzip, json, re, sys

src, out = sys.argv[1:3]
HOST = re.compile(r"^\|\|([a-z0-9-]+(?:\.[a-z0-9-]+)+)\^?(?:\$(.*))?$")
PATH = re.compile(r"^\|\|([a-z0-9-]+(?:\.[a-z0-9-]+)+)(/[^*^|$]{3,})(?:\$(.*))?$")
PLAIN = {"third-party", "3p", "popup", "all", "important"}
TYPES = PLAIN | {"script", "image", "subdocument", "xmlhttprequest", "stylesheet", "~third-party", "media"}
# Đừng bao giờ chặn cả máy chủ của các dịch vụ này: đăng nhập, xác minh, tìm kiếm, thư viện dùng chung.
KEEP = {"google.com", "googleapis.com", "gstatic.com", "cloudflare.com", "facebook.com", "facebook.net", "baidu.com", "bing.com", "qq.com",
        "jsdelivr.net", "github.com", "githubusercontent.com", "youtube.com", "hcaptcha.com", "recaptcha.net", "amazonaws.com", "cloudfront.net"}

hosts, core, allowed, paths, css = set(), set(), set(), set(), {}


def read(name):
    with open(f"{src}/{name}", encoding="utf8") as f:
        return [l.strip() for l in f if l.strip() and l[0] not in "![" ]


def options(o):
    return set(o.split(",")) if o else set()


for name, small in [("abpvn.txt", 1), ("easylist_thirdparty.txt", 1), ("easylist_adservers_popup.txt", 1), ("adultp.txt", 1), ("adult.txt", 1),
                    ("china.txt", 0), ("easylist_adservers.txt", 0)]:
    for l in read(name):
        if l.startswith("@@"):
            m = HOST.match(l[2:])
            if m and "domain=" not in (m[2] or ""):
                allowed.add(m[1])
        elif "##" in l and "#@#" not in l:
            if name not in ("abpvn.txt", "china.txt"):
                continue
            where, sel = l.split("##", 1)
            if sel.startswith(("+js", "^")) or ":-abp" in sel or ":has-text" in sel or ":style" in sel or "{" in sel or "~" in where:
                continue
            if not where and name == "china.txt":
                continue
            for d in where.split(",") if where else [""]:
                if "*" not in d and "/" not in d:
                    css.setdefault(d, []).append(sel)
        elif m := HOST.match(l):
            if options(m[2]) <= PLAIN:
                hosts.add(m[1])
                if small:
                    core.add(m[1])
        elif name == "abpvn.txt" and (m := PATH.match(l)) and options(m[3]) <= TYPES:
            paths.add(m[1] + m[2])


def under(h, s):
    p = h.split(".")
    return any(".".join(p[i:]) in s for i in range(1, len(p) - 1))


# Mạng quảng cáo lớn mà danh sách gốc chỉ ghi theo luật riêng.
BIG = """doubleclick.net googlesyndication.com googleadservices.com adservice.google.com adnxs.com popads.net popcash.net propellerads.com exoclick.com juicyads.com adsterra.com onclickads.net mgid.com taboola.com outbrain.com admicro.vn adtima.vn eclick.vn ambientplatform.vn innity.com
    onclickads.net googletagservices.com amazon-adsystem.com criteo.com pubmatic.com rubiconproject.com hilltopads.net clickadu.com""".split()
drop = (allowed | KEEP) - set(BIG)
hosts |= set(BIG)
core |= set(BIG)
hosts = {h for h in hosts if h not in drop}
hosts = sorted(h for h in hosts if not under(h, hosts))
core = sorted((core & set(hosts)))
data = {"hosts": hosts, "core": core, "paths": sorted(paths), "css": {k: css[k] for k in sorted(css)}}
raw = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode()
with open(out, "wb") as f:
    f.write(gzip.compress(raw, 9, mtime=0))
print(len(hosts), "máy chủ,", len(core), "cho iPad,", len(paths), "đường dẫn,", len(css), "trang có luật ẩn,", len(raw) // 1024, "KB")
