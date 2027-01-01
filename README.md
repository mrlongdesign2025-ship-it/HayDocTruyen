# HayDocTruyen

App đọc truyện cho Android và iPad (Flutter 3.41.5): trình duyệt trong app, bóc tách
truyện từ trang web, nhập file EPUB / TXT / HTML / ZIP, dịch Trung - Việt, nghe truyện.
Không có SDK quảng cáo.

## Build Android

    flutter pub get
    flutter test
    flutter build apk --release --split-per-abi

Khoá ký nằm ở `android/app/tutruyen.jks`, mật khẩu ở `android/key.properties`.
Giữ kỹ hai file này: mất khoá thì không cài đè bản cập nhật được. Không đưa lên Git.

## Build iPad / iPhone

Cần Xcode trên máy Mac và một Apple ID.

    flutter pub get
    open ios/Runner.xcworkspace

Trong Xcode: Runner > Signing & Capabilities > chọn Team, đổi Bundle Identifier nếu bị
trùng, cắm iPad rồi bấm Run. Apple ID miễn phí: app chạy 7 ngày rồi phải cài lại.

Không có máy Mac: mỗi lần đẩy mã lên nhánh `main`, GitHub Actions (`.github/workflows/ios.yml`)
build file IPA (ký tạm, đã qua `tool/check_ipa.py`) và đăng vào mục Releases. Cài bằng
Sideloadly, SideStore hoặc AltStore: công cụ ký lại bằng Apple ID của người cài. Nếu kho mã công khai, có thể thêm nguồn này vào
SideStore hoặc AltStore để cài và cập nhật ngay trong store:

    https://github.com/<chủ kho>/<tên kho>/releases/latest/download/source.json

## Dịch

- **Dịch nhanh**: chạy trên máy, không cần mạng. Từ điển `assets/dict/zhvi.tsv.gz`, mỗi
  dòng `từ, nghĩa, độ hiếm, từ loại, cờ biên soạn tay`. Sửa nghĩa trong `tool/curated.txt`
  (mục sau thắng mục trước), rồi:

      cd tool && python3 -I build_dict.py <thư mục dữ liệu> ../assets/dict/zhvi.tsv.gz

- **Dịch AI**: gọi Claude API bằng khoá người dùng nhập trong tab Cá nhân.

Nguồn và giấy phép dữ liệu: `assets/dict/LICENSES.txt`.

## Thể loại, tên và bìa truyện

Khi tải, app đọc thể loại trên trang nguồn, gộp các cách viết về một tên (`lib/services/genres.dart`) và
xếp truyện vào kệ tương ứng ở trang chủ. Truyện tải từ bản cũ được hỏi lại trang nguồn một lần.
Tên, bìa và thể loại tự sửa được giữ nguyên khi cập nhật chương mới.

## Tên quốc tế

Phim, sách, bài hát, trò chơi và người nước ngoài giữ tên quốc tế khi dịch nhanh; tác phẩm gốc Trung vẫn
dịch sang tiếng Việt. Dữ liệu lấy từ Wikidata (CC0), dựng lại bằng `tool/get_wikidata.py`,
`tool/get_wikidata_cn.py` rồi `tool/build_world.py`.

## Gửi truyện qua Wi-Fi

Thư viện → nút chuyển truyện, hoặc nhấn giữ một truyện → "Gửi sang máy khác". Gửi cả bộ hoặc
tách một đoạn chương. Máy nhận mở màn "Nhận truyện" (máy chủ HTTP cổng 45871, chỉ chạy khi màn
này mở) và phải bấm đồng ý; máy gửi dò các địa chỉ cùng mạng để tìm. Dữ liệu đi thẳng giữa hai
máy, không mã hoá, nên chỉ gửi tới địa chỉ trong mạng nội bộ. Truyện đã có thì ghép thêm chương
thiếu, không đè nội dung cũ. Mã: `lib/services/share.dart`, `LibraryDb.shareBook/importShared`.
## Chặn quảng cáo

Trình duyệt trong app chặn theo `assets/adblock/rules.json.gz` (gộp từ ABPVN và EasyList) và
`lib/services/ad_script.dart` (tự mở tab, tự nhảy trang, lớp phủ). Cập nhật danh sách:
tải các tệp ghi ở đầu `tool/build_adblock.py` rồi chạy script đó.

## Giọng đọc

Người dùng tải giọng trong app, có kiểm mã băm. Giọng Hà Nội (Khánh Vy, Phương Linh) là mô hình KorvaTTS đã nén 8 bit, nằm ở nhánh `giong`; VAIS lấy từ trang phát hành sherpa-onnx.
`lib/services/prosody.dart` chia đoạn văn thành từng hơi, đặt khoảng nghỉ, lấy hơi, và cân độ to. Mô hình luôn chạy ở nhịp 1,25 (chậm hơn thì hay nuốt chữ); nhanh chậm theo ý người nghe được chỉnh lúc phát.
Nguồn và giấy phép: `assets/dict/VOICES.txt`. Thử với mô hình thật trên Linux:

    VOICES=<thư mục chứa các tệp đã tải> \
    LD_LIBRARY_PATH=~/.pub-cache/hosted/pub.dev/sherpa_onnx_linux-2.0.4/linux/x64 \
    flutter test test/voices_test.dart

## Cấu trúc

| Đường dẫn | Việc |
|---|---|
| `lib/services/extractor.dart` | Nhận diện mục lục, nội dung chương, nút chương sau |
| `lib/services/page_fetcher.dart` | Tải HTML; trang dựng bằng JavaScript thì tải qua WebView |
| `lib/services/novel_service.dart` | Tải song song tới hết truyện, chậm lại khi trang quá tải, tải tiếp, cập nhật chương mới |
| `lib/services/background.dart` | Giữ việc tải chạy khi tắt màn hình |
| `lib/services/file_import.dart` | Đọc EPUB, TXT, HTML, ZIP |
| `lib/services/narration.dart` | Đọc thành tiếng, chạy nền |
| `lib/services/voices.dart`, `neural_speaker.dart` | Tải và chạy giọng nữ trên máy (sherpa-onnx) |
| `lib/services/web_translation.dart` | Dịch trang web ngay trong trình duyệt |
| `lib/translate/` | Dịch nhanh và Dịch AI |
| `lib/data/db.dart` | Tủ truyện SQLite |
| `lib/ui/`, `lib/screens/` | Giao diện |
| `tool/logo/make.js` | Vẽ logo và xuất mọi cỡ icon: `node tool/logo/make.js .` |

Trang nào app nhận sai nội dung: điền CSS selector ở mục "Nâng cao", hoặc thêm
selector của trang đó vào `_contentSelectors` trong `extractor.dart`.
