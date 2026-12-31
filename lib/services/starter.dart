import '../data/db.dart';
import '../models.dart';

/// Hai cuốn có sẵn lúc mở app lần đầu: hướng dẫn, và một truyện ngắn tiếng Trung
/// (tự viết cho app) để thử dịch.
Future<void> addStarterBooks(LibraryDb db) async {
  if ((await db.settings())['starter'] == 'done') return;
  if ((await db.books()).isEmpty) {
    await db.addParsedBook(_sample);
    await db.addParsedBook(_guide);
  }
  await db.saveSetting('starter', 'done');
}

const _guide = ParsedBook(
  title: 'Sổ tay HayDocTruyen',
  author: 'HayDocTruyen',
  description: 'Cách tải truyện từ web, nhập file, dịch truyện tiếng Trung và nghe đọc.',
  genres: ['Hướng dẫn'],
  chapters: [
    ParsedChapter(
      'Tải truyện từ một trang web',
      'Mở tab Khám phá, gõ tên truyện hoặc dán địa chỉ trang.\n'
          'Khi đã vào trang giới thiệu truyện, bấm nút Bóc tách ở góc dưới. App đọc mục lục, cho bạn chọn khoảng chương rồi tải về đọc không cần mạng.\n'
          'Nếu trang không có mục lục, hãy mở chương đầu rồi bấm Bóc tách. App sẽ lần theo nút Chương sau.\n'
          'Truyện cần đăng nhập thì đăng nhập ngay trong trình duyệt của app. Chương trả phí mà tài khoản chưa mua thì app không tải được.\n'
          'Chỉ tải những truyện bạn có quyền đọc và lưu về máy.',
    ),
    ParsedChapter(
      'Nhập file có sẵn',
      'Trong tab Khám phá, chọn Nhập file. App đọc được EPUB, TXT, HTML và file ZIP chứa các loại đó.\n'
          'File TXT được tự chia chương theo dòng bắt đầu bằng Chương, Hồi, Quyển hoặc 第…章. Truyện Trung mã GBK cũng mở được.\n'
          'File truyện bấm tải trong trình duyệt của app sẽ tự vào thư viện.',
    ),
    ParsedChapter(
      'Đọc truyện tiếng Trung',
      'Truyện tiếng Trung có ba cách đọc: Bản gốc, Dịch nhanh và Dịch AI. Đổi ngay trong màn đọc, ở nút chữ Aa.\n'
          'Dịch nhanh chạy trên máy, không cần mạng và miễn phí. Câu văn theo lối dịch từng cụm, đủ để theo dõi truyện.\n'
          'Dịch AI cho câu văn mượt và sát nghĩa hơn. Cách này cần khoá API Claude của riêng bạn, nhập trong tab Cá nhân, và tính tiền theo lượng chữ.\n'
          'Nhấn giữ một đoạn văn để xem câu gốc hoặc sửa cách gọi một tên riêng. Tên đã sửa được dùng cho cả truyện.\n'
          'Khi mở một trang web tiếng Trung, bấm nút Dịch trang để đọc ngay bằng tiếng Việt.',
    ),
    ParsedChapter(
      'Nghe truyện',
      'Bấm nút tai nghe trong trang truyện hoặc trong màn đọc. Bấm Tải giọng nữ trong màn nghe để dùng giọng nữ miễn phí, không cần mạng. Chưa tải thì app dùng giọng tiếng Việt có sẵn trên máy, tự chuyển chương và vẫn đọc khi tắt màn hình.\n'
          'Nếu nghe sai giọng, hãy cài giọng tiếng Việt trong phần cài đặt Chuyển văn bản thành giọng nói của máy.\n'
          'Hẹn giờ tắt và tốc độ đọc nằm trong màn nghe.',
    ),
  ],
);

const _sample = ParsedBook(
  title: '青石山下',
  author: '阿河',
  description: '山村少年陆青在山洞里捡到一块古老的玉佩，从此踏上了修仙之路。',
  genres: ['仙侠'],
  chapters: [
    ParsedChapter(
      '第一章 山洞里的玉佩',
      '天还没有亮，陆青就背着竹篓上了山。\n'
          '昨夜下了一场大雨，山路很滑。他走得很慢，心里却很着急。母亲的病越来越重，他必须在今天找到那种草药。\n'
          '“陆青，你一个人上山，小心一点！”村口的老人喊道。\n'
          '陆青回头笑了笑：“放心，我很快就回来。”\n'
          '走到半山腰，他忽然看见一个从来没有见过的山洞。洞口很小，里面却有一道淡淡的青色光芒。\n'
          '陆青犹豫了片刻，还是走了进去。\n'
          '山洞里很冷，石壁上刻着许多奇怪的文字。在一块石头上，放着一块古老的玉佩。\n'
          '他刚刚伸出手，玉佩突然发出一道光芒，瞬间飞进了他的身体。\n'
          '陆青大吃一惊，脸色苍白。就在这时，一个苍老的声音在他的脑海中响了起来。\n'
          '“小子，三百年了，你是第一个走进这里的人。”',
    ),
    ParsedChapter(
      '第二章 苍老的声音',
      '“你是谁？”陆青后退了两步，紧紧握着手中的柴刀。\n'
          '“老夫是谁，已经不重要了。”那个声音叹了口气，“重要的是，你想不想救你的母亲？”\n'
          '陆青沉默了。过了很久，他才低声说道：“想。”\n'
          '“很好。”老人笑了，“从今天开始，我教你修炼。等你到了练气三层，就可以自己炼制丹药。”\n'
          '陆青点了点头。他不知道，这个决定将会改变他的一生。\n'
          '一股温暖的灵气缓缓流进他的丹田。他闭上眼睛，第一次听见了风的声音。\n'
          '三天之后，陆青回到了村子。母亲站在门前，眼中满是泪水。\n'
          '“娘，我回来了。”他说，“以后，我不会再让你受苦了。”',
    ),
  ],
);
