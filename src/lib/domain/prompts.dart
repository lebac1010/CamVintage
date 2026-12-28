/// A reason to go out with the camera. A new one every Thursday, the same on every phone, no network needed.
class Prompt {
  const Prompt(this.title, this.brief, this.tips);
  final String title, brief;
  final List<String> tips;

  static int weekOf(DateTime t) => t.toUtc().difference(DateTime.utc(2026, 1, 1)).inDays ~/ 7;
  static Prompt of(int week) => prompts[week % prompts.length];
  static int daysLeft(DateTime t) => 7 - t.toUtc().difference(DateTime.utc(2026, 1, 1)).inDays % 7;
}

const prompts = [
  Prompt('Ánh sáng qua cửa', 'Tìm một ô cửa và để ánh sáng kể chuyện.', ['Đứng chếch, đừng chụp thẳng vào nguồn sáng', 'Giảm phơi sáng để giữ hình dạng vệt nắng']),
  Prompt('Một màu duy nhất', 'Cả khung hình chỉ xoay quanh một màu.', ['Bước lại gần cho tới khi màu khác biến mất', 'Thử Độ đậm âm cho các màu còn lại']),
  Prompt('Người lạ quay lưng', 'Kể về một người mà không cho thấy khuôn mặt.', ['Dáng đứng và bàn tay nói rất nhiều', 'Xin phép nếu bạn đứng gần']),
  Prompt('Mưa', 'Trời mưa, và bạn vẫn mang máy theo.', ['Phim đêm bắt đèn đường ướt rất đẹp', 'Lấy nét vào giọt nước trên kính']),
  Prompt('Bữa sáng', 'Chụp thứ bạn thật sự ăn sáng nay.', ['Ánh sáng cửa sổ là đủ', 'Chụp cả bát đã ăn dở']),
  Prompt('Đường chéo', 'Để một đường chéo dẫn mắt người xem.', ['Cầu thang, bóng đổ, dây điện', 'Nghiêng máy có chủ ý']),
  Prompt('Không người', 'Một nơi thường đông, lúc nó vắng.', ['Đi thật sớm', 'Để khoảng trống chiếm phần lớn khung']),
  Prompt('Bàn tay', 'Bàn tay đang làm một việc gì đó.', ['Lại gần hơn bạn nghĩ', 'Phim đen trắng làm nổi kết cấu']),
];
