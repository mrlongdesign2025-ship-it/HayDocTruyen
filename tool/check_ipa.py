"""Soát IPA trước khi phát hành: mọi lỗi cấu trúc khiến iPad hoặc công cụ ký từ chối đều làm hỏng bản dựng."""
import plistlib, re, struct, sys, zipfile

ARM64 = 0x0100000C
errors, notes = [], []


def need(ok, msg):
    if not ok:
        errors.append(msg)


def macho(b, name):
    """Đọc phần đầu tệp chạy: kiến trúc, bản iOS tối thiểu, SDK, mã hoá, chữ ký."""
    if b[:4] == b"\xca\xfe\xba\xbe":
        n = struct.unpack(">I", b[4:8])[0]
        archs = [struct.unpack(">5I", b[8 + 20 * i:28 + 20 * i]) for i in range(n)]
        need([a[0] for a in archs] == [ARM64], f"{name}: có kiến trúc ngoài arm64")
        b = b[archs[0][2]:archs[0][2] + archs[0][3]]
    magic, cpu, _, _, count, _, _, _ = struct.unpack("<8I", b[:32])
    need(magic == 0xFEEDFACF and cpu == ARM64, f"{name}: không phải arm64")
    r, at = {"signed": False}, 32
    for _ in range(count):
        cmd, size = struct.unpack("<2I", b[at:at + 8])
        if cmd == 0x32:
            platform, r["min"], r["sdk"] = struct.unpack("<3I", b[at + 8:at + 20])
            need(platform == 2, f"{name}: dựng cho máy ảo, không phải iPad thật")
        elif cmd == 0x2C:
            need(struct.unpack("<I", b[at + 16:at + 20])[0] == 0, f"{name}: tệp chạy đang bị mã hoá")
        elif cmd == 0x1D:
            r["signed"] = True
        at += size
    need(r["signed"], f"{name}: chưa có chữ ký")
    return r


def ver(v):
    return f"{v >> 16}.{v >> 8 & 255}"


def main(path):
    z = zipfile.ZipFile(path)
    need(z.testzip() is None, "tệp nén hỏng")
    names = z.namelist()
    app = "Payload/Runner.app/"
    need(all(n.startswith("Payload/") for n in names), "có tệp nằm ngoài Payload")
    need(not any("__MACOSX" in n or n.endswith(".DS_Store") for n in names), "có tệp rác của macOS")
    need(not any((z.getinfo(n).external_attr >> 16) & 0o170000 == 0o120000 for n in names), "có liên kết tượng trưng")
    need(not any(".appex/" in n for n in names), "có phần mở rộng, tốn thêm App ID của tài khoản miễn phí")
    need(app + "embedded.mobileprovision" not in names, "còn hồ sơ cấp phép của người khác")
    need(app + "PrivacyInfo.xcprivacy" in names, "thiếu bản khai quyền riêng tư")
    need(app + "Assets.car" in names, "thiếu biểu tượng")
    need(app + "_CodeSignature/CodeResources" in names, "app chưa ký tạm")

    main_info = plistlib.loads(z.read(app + "Info.plist"))
    least = tuple(int(x) for x in main_info["MinimumOSVersion"].split("."))
    need(2 in main_info["UIDeviceFamily"], "không khai báo iPad")
    need("UIApplicationSceneManifest" in main_info, "thiếu UIScene, bắt buộc với SDK iOS 27")
    need(not main_info.get("NSAppTransportSecurity", {}).get("NSAllowsArbitraryLoads"), "mở toàn bộ kết nối không mã hoá")

    ids = set()
    bundles = [app] + sorted({m.group(0) for n in names if (m := re.match(re.escape(app) + r"Frameworks/[^/]+\.framework/", n))})
    for d in bundles:
        name = d.rstrip("/").split("/")[-1]
        info = plistlib.loads(z.read(d + "Info.plist"))
        bid = info["CFBundleIdentifier"]
        need(re.fullmatch(r"[A-Za-z0-9.-]+", bid), f"{name}: mã gói sai ký tự: {bid}")
        need(bid not in ids, f"{name}: trùng mã gói {bid}")
        ids.add(bid)
        exe = d + info["CFBundleExecutable"]
        need(exe in names, f"{name}: thiếu tệp chạy")
        if exe not in names:
            continue
        need(z.getinfo(exe).external_attr >> 16 & 0o111, f"{name}: tệp chạy thiếu quyền chạy")
        need(d + "_CodeSignature/CodeResources" in names, f"{name}: chưa ký")
        m = macho(z.read(exe), name)
        if "min" in m:
            need((m["min"] >> 16, m["min"] >> 8 & 255) <= least, f"{name}: đòi iOS {ver(m['min'])}, cao hơn app")
        notes.append(f"{name}: iOS {ver(m['min'])}+, SDK {ver(m['sdk'])}" if "min" in m else name)
    print("\n".join(notes))
    if errors:
        sys.exit("IPA KHÔNG ĐẠT:\n- " + "\n- ".join(errors))
    print(f"IPA đạt: {len(bundles)} gói, bản {main_info['CFBundleShortVersionString']} ({main_info['CFBundleVersion']})")


main(sys.argv[1])
