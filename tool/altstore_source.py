"""Tạo danh mục source.json để thêm app vào AltStore hoặc SideStore (kho mã phải công khai)."""
import datetime, json, os, plistlib, sys, zipfile

repo, ipa, out = sys.argv[1:4]
with zipfile.ZipFile(ipa) as z:
    info = plistlib.loads(z.read("Payload/Runner.app/Info.plist"))
base = f"https://github.com/{repo}/releases/latest/download"
about = "Đọc, nghe, tải và dịch truyện Trung Việt, không quảng cáo."
app = {
    "name": "HayDocTruyen",
    "bundleIdentifier": info["CFBundleIdentifier"],
    "developerName": "HayDocTruyen",
    "subtitle": "Đọc và nghe truyện",
    "localizedDescription": about,
    "iconURL": f"{base}/logo.png",
    "tintColor": "#F5D03C",
    "versions": [{
        "version": info["CFBundleShortVersionString"],
        "buildVersion": info["CFBundleVersion"],
        "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "localizedDescription": about,
        "downloadURL": f"{base}/HayDocTruyen.ipa",
        "size": os.path.getsize(ipa),
        "minOSVersion": info["MinimumOSVersion"],
    }],
    "appPermissions": {"entitlements": [], "privacy": {}},
}
with open(out, "w", encoding="utf8") as f:
    json.dump({"name": "HayDocTruyen", "identifier": "io.reader.haydoctruyen.source", "apps": [app]}, f, ensure_ascii=False, indent=2)
