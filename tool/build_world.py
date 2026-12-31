"""Gộp dữ liệu Wikidata (tool/get_wikidata.py) thành assets/dict/quocte.tsv.gz.
Dùng: python3 -I tool/build_world.py <thư mục raw> <VietPhrase k=v> assets/dict/zhvi.tsv.gz assets/dict/quocte.tsv.gz"""
import collections, glob, gzip, json, os, re, sys

raw, vpfile, dictfile, out = sys.argv[1:5]
# Tác phẩm của tác giả, đạo diễn, ca sĩ Trung Hoa mà mục từ không ghi quốc gia.
CN = set(json.load(open(raw + "/../cn.json"))) if os.path.exists(raw + "/../cn.json") else set()
# Kinh điển Trung Hoa: nhãn tiếng Anh là bản dịch, không phải tên gốc.
CLASSIC = set("孙子兵法 论语 道德经 易经 周易 诗经 尚书 礼记 春秋 左传 孟子 庄子 老子 墨子 韩非子 荀子 列子 史记 汉书 后汉书 三国志 资治通鉴 山海经 楚辞 离骚 大学 中庸 孝经 尔雅 说文解字 黄帝内经 本草纲目 三十六计 战国策 吕氏春秋 淮南子 搜神记 世说新语 百家姓 三字经 千字文 弟子规 唐诗三百首 西游记 红楼梦 水浒传 三国演义 金瓶梅 封神演义 聊斋志异 儒林外史 西厢记 牡丹亭 窦娥冤 桃花扇 长恨歌 木兰辞 花木兰 梁山伯与祝英台 白蛇传 牛郎织女 阿Q正传 呐喊 彷徨 茶馆 骆驼祥子 围城 边城 二泉映月 高山流水 广陵散 十面埋伏 清明上河图 康熙字典 四库全书 永乐大典 四书五经 四书 五经 六韬 太平广记 太平御览 菜根谭 随园食单 茶经 水经注 天工开物 梦溪笔谈 齐民要术 九章算术 孙悟空 猪八戒 沙悟净 唐僧 哪吒 二郎神 关羽 诸葛亮 围棋 象棋 麻将".split())
simp, words = {}, set()
for l in gzip.open(dictfile, "rt", encoding="utf8"):
    if l.startswith("#T "):
        r = l[3:].rstrip("\n")
        simp.update(zip(r[::2], r[1::2]))
    elif l[0] != "#":
        words.add(l.split("\t")[0])
vp = {l.split("=", 1)[0] for l in open(vpfile, encoding="utf8")}
MARK = re.compile(r"[\s·・•‧．:：,，!！?？\-—~～、]")
HAN = re.compile("^[\u3400-\u9fff]+$")


def key(z):
    z = re.sub(r"\s*[（(][^）)]*[）)]\s*$", "", z)
    return "".join(simp.get(c, c) for c in z)


SURNAMES = set("赵钱孙李周吴郑王冯陈蒋沈韩杨朱秦许何吕张孔曹严金魏陶姜谢邹苏潘范彭鲁马方任袁柳唐薛雷贺汤罗郝安常乐于傅康伍余顾孟黄穆萧尹姚邵汪毛米贝明戴宋庞熊纪舒项祝董梁杜阮蓝季贾路江童颜郭梅盛林钟徐邱骆高夏蔡田胡凌霍万柯卢莫房丁邓洪包石崔吉龚程裴陆翁白乔叶温庄连易廖聂曾关游楚夜墨君风花宝蝶")
# Chữ hư từ: tên phim như 记得我 (Remember Me) trùng với lời nói thường.
PLAIN = set("我你他她它们的了是在有不这那就也都与和之一个人得很太")
seen, chinese, names, votes, voted = collections.defaultdict(collections.Counter), {}, {}, collections.defaultdict(collections.Counter), set()
for f in glob.glob(raw + "/*.json"):
    kind = os.path.basename(f).split("-")[0]
    for q, n, en, z, cn in json.load(open(f, encoding="utf8")):
        k0 = key(z)
        k = MARK.sub("", k0)
        cn = cn or q in CN or k in CLASSIC
        en = re.sub(r"\s*\([^)]*\)$", "", en).strip()
        # Tên trống, còn chữ Hán, quá dài thì bỏ. Tên có chữ La-tinh sẵn thì không cần.
        if not HAN.match(k) or not re.search("[A-Za-z0-9]", en) or re.search("[\u3040-\u9fff]", en) or len(en) > 70 or len(k) > 20:
            continue
        person = kind.startswith("nguoi") or kind.startswith("nv") and bool(re.search("[·・•‧．]", k0))
        if cn:
            if not person:
                chinese[k] = max(chinese.get(k, 0), n)
            continue
        parts = re.split("[·・•‧．]", k0)
        if person and len(parts) > 1 and len(parts) == len(en.split()):
            for p, e in zip(parts, en.split()):
                if (q, p) not in voted and len(p) > 1 and re.match(r"^[A-ZÀ-Þ][\w'’-]+$", e):
                    votes[p][e] += 1
                    voted.add((q, p))
        if kind.startswith("nguoi") or (person and len(parts) > 1):
            if len(parts) > 1 and len(k) >= 4 and n > names.get(k, (0,))[0]:
                names[k] = (n, en)
        elif not person:
            seen[k][en] = max(seen[k][en], n)
            if kind.startswith("nhom") and re.search("(乐队|乐团|合唱团|组合)$", k):
                short = re.sub("(乐队|乐团|合唱团|组合)$", "", k)
                if len(short) > 1:
                    seen[short][en] = max(seen[short][en], n)

works = {}
for k, c in seen.items():
    top = c.most_common(2)
    # Tên trùng nhau mà không cái nào nổi trội, hoặc cụm thường ngày của tác phẩm ít người biết: để dịch nghĩa.
    a, b = [re.sub(r"\W|^the ", "", e.lower().replace("&", "and")) for e, _ in (top * 2)[:2]]
    if len(top) > 1 and top[1][1] * 2 > top[0][1] and a not in b and b not in a:
        continue
    if (k in vp or k in words) and top[0][1] < 15:
        continue
    works[k] = (top[0][1], top[0][0])

res = {}
sound = collections.Counter(c for p, v in votes.items() for c in p for _ in range(min(sum(v.values()), 20)))
SOUND = {c for c, _ in sound.most_common(260)} - set("白天小大山史爷图人金马龙王女子花雪风云星月水火石木林海日心安美")


def add(k, en, flag):
    if k in res and res[k][0] != en:
        # Cùng chữ mà khác tên: tên người thắng ở ngoài, tác phẩm thắng trong 《》.
        res.setdefault(k + "\0" + flag, (en, flag))
    else:
        res[k] = (en, res.get(k, ("", ""))[1] + flag)


for k, (n, en) in works.items():
    if chinese.get(k, 0) * 5 >= n or len(k) < 2 or (len(k) == 2 and n < 20):
        continue
    # Ngoài ngoặc chỉ nhận tên rất nổi tiếng và không phải từ thường.
    heard = sum(c in SOUND for c in k) / len(k)
    free = n >= 40 and k not in words and k not in chinese and not PLAIN & set(k) and (len(k) >= 5 or len(k) >= 3 and k not in vp) and (heard >= (0.99 if len(k) <= 4 else 0.6) or n >= 80 and len(k) >= 4 and k[1:] not in words and k[:-1] not in words)
    add(k, en, "wn" if free else "w")
for k, (n, en) in names.items():
    if k not in words:
        add(k, en, "n")
for p, c in votes.items():
    e, m = c.most_common(1)[0]
    share = m / sum(c.values())
    if share < 0.4:
        continue
    alone = p not in words and share >= 0.6 and (len(p) >= 4 and m >= 3 or len(p) == 3 and m >= 5 or m >= 12 and len(set(p)) == 2 and p[0] not in SURNAMES)
    add(p, e, "pn" if alone else "p")

# Tên gọi quen ở Trung Quốc đại lục mà Wikidata không ghi.
for l in """使命召唤=Call of Duty|我的世界=Minecraft|机器猫=Doraemon|福尔摩斯探案集=Sherlock Holmes|神奇宝贝=Pokémon|宠物小精灵=Pokémon|宝可梦=Pokémon|龙珠=Dragon Ball|魔兽世界=World of Warcraft|魔兽争霸=Warcraft|星际争霸=StarCraft|守望先锋=Overwatch|绝地求生=PUBG|侠盗猎车手=Grand Theft Auto|刺客信条=Assassin's Creed|最终幻想=Final Fantasy|塞尔达传说=The Legend of Zelda|超级马里奥=Super Mario|暗黑破坏神=Diablo|反恐精英=Counter-Strike|死神=Bleach|圣斗士星矢=Saint Seiya|灌篮高手=Slam Dunk|死亡笔记=Death Note|全职猎人=Hunter × Hunter|东京喰种=Tokyo Ghoul|咒术回战=Jujutsu Kaisen|机动战士高达=Mobile Suit Gundam|新世纪福音战士=Neon Genesis Evangelion""".split("|"):
    k, en = l.split("=")
    k0 = res.get(k, ("", ""))[1]
    res[k] = (en, k0 if "w" in k0 else "w")

lines = sorted(f"{k.split(chr(0))[0]}\t{en}\t{f}" for k, (en, f) in res.items())
with open(out, "wb") as f:
    f.write(gzip.compress(("\n".join(lines) + "\n").encode(), 9, mtime=0))
c = collections.Counter(x for l in lines for x in l.rsplit("\t", 1)[1])
print(len(lines), "dòng", dict(c), os.path.getsize(out) // 1024, "KB; tác phẩm gốc Trung bỏ qua:", len(chinese))
