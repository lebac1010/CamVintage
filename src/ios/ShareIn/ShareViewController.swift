import UIKit
import UniformTypeIdentifiers

/// "Share to RetroReel": leaves the files in the folder both parts of the app can read. RetroReel picks them up when it opens.
final class ShareViewController: UIViewController {
  /// Moving, done, unreadable, some moved, all moved: in the first language of the phone that RetroReel speaks.
  private static let says = Locale.preferredLanguages.lazy.compactMap { tongues[String($0.prefix { $0 != "-" })] }.first ?? tongues["en"]!
  private static let tongues = [
    "en": ["Moving to RetroReel", "Done", "RetroReel can't read this file.", "%1$d of %2$d files moved. Open RetroReel to develop them.", "Moved to RetroReel. Open the app to develop."],
    "vi": ["Đang chuyển sang RetroReel", "Xong", "RetroReel không đọc được tệp này.", "Đã chuyển %1$d trên %2$d tệp. Mở RetroReel để tráng.", "Đã chuyển sang RetroReel. Mở ứng dụng để tráng."],
    "ar": ["جارٍ النقل إلى RetroReel", "تم", "لا يستطيع RetroReel قراءة هذا الملف.", "نُقل %1$d من %2$d من الملفات. افتح RetroReel لتحميضها.", "تم النقل إلى RetroReel. افتح التطبيق للتحميض."],
    "de": ["Wird an RetroReel übergeben", "Fertig", "RetroReel kann diese Datei nicht lesen.", "%1$d von %2$d Dateien übergeben. Öffne RetroReel, um sie zu entwickeln.", "An RetroReel übergeben. Öffne die App zum Entwickeln."],
    "es": ["Pasando a RetroReel", "Listo", "RetroReel no puede leer este archivo.", "Se pasaron %1$d de %2$d archivos. Abre RetroReel para revelarlos.", "Ya está en RetroReel. Abre la app para revelar."],
    "fr": ["Transfert vers RetroReel", "Terminé", "RetroReel ne peut pas lire ce fichier.", "%1$d fichiers sur %2$d transférés. Ouvrez RetroReel pour les développer.", "Transféré vers RetroReel. Ouvrez l’app pour développer."],
    "hi": ["RetroReel में भेजा जा रहा है", "हो गया", "RetroReel यह फ़ाइल नहीं पढ़ सकता।", "%2$d में से %1$d फ़ाइलें पहुँचीं। डेवलप करने के लिए RetroReel खोलें।", "RetroReel में पहुँच गया। डेवलप करने के लिए ऐप खोलें।"],
    "id": ["Memindahkan ke RetroReel", "Selesai", "RetroReel tidak dapat membaca file ini.", "%1$d dari %2$d file dipindahkan. Buka RetroReel untuk mencucinya.", "Sudah di RetroReel. Buka aplikasi untuk mencuci."],
    "it": ["Trasferimento in RetroReel", "Fine", "RetroReel non riesce a leggere questo file.", "Trasferiti %1$d file su %2$d. Apri RetroReel per svilupparli.", "Trasferito in RetroReel. Apri l’app per sviluppare."],
    "ja": ["RetroReelに送っています", "完了", "RetroReelはこのファイルを読み込めません。", "%2$d件中%1$d件を送りました。RetroReelを開いて現像してください。", "RetroReelに送りました。アプリを開いて現像してください。"],
    "ko": ["RetroReel로 옮기는 중", "완료", "RetroReel에서 이 파일을 읽을 수 없습니다.", "파일 %2$d개 중 %1$d개를 옮겼습니다. RetroReel을 열어 현상하세요.", "RetroReel로 옮겼습니다. 앱을 열어 현상하세요."],
    "my": ["RetroReel သို့ ရွှေ့နေသည်", "ပြီးပြီ", "RetroReel က ဤဖိုင်ကို မဖတ်နိုင်ပါ။", "ဖိုင် %2$d ခုအနက် %1$d ခု ရွှေ့ပြီးပါပြီ။ ဖလင်ဆေးရန် RetroReel ကို ဖွင့်ပါ။", "RetroReel သို့ ရွှေ့ပြီးပါပြီ။ ဖလင်ဆေးရန် အက်ပ်ကို ဖွင့်ပါ။"],
    "pt": ["Enviando para o RetroReel", "Concluído", "O RetroReel não consegue ler este arquivo.", "%1$d de %2$d arquivos enviados. Abra o RetroReel para revelá-los.", "Enviado para o RetroReel. Abra o app para revelar."],
    "ru": ["Передача в RetroReel", "Готово", "RetroReel не может прочитать этот файл.", "Передано файлов: %1$d из %2$d. Откройте RetroReel, чтобы проявить их.", "Передано в RetroReel. Откройте приложение, чтобы проявить."],
    "th": ["กำลังย้ายไปที่ RetroReel", "เสร็จสิ้น", "RetroReel อ่านไฟล์นี้ไม่ได้", "ย้ายแล้ว %1$d จาก %2$d ไฟล์ เปิด RetroReel เพื่อล้างฟิล์ม", "ย้ายไปที่ RetroReel แล้ว เปิดแอปเพื่อล้างฟิล์ม"],
    "tr": ["RetroReel’e aktarılıyor", "Bitti", "RetroReel bu dosyayı okuyamıyor.", "%2$d dosyadan %1$d tanesi aktarıldı. Banyo etmek için RetroReel’i aç.", "RetroReel’e aktarıldı. Banyo etmek için uygulamayı aç."],
    "zh": ["正在移到 RetroReel", "完成", "RetroReel 无法读取此文件。", "已移动 %2$d 个文件中的 %1$d 个。打开 RetroReel 即可冲洗。", "已移到 RetroReel。打开应用即可冲洗。"],
  ]
  private let words = UILabel()
  private let button = UIButton(type: .system)

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor(red: 0.09, green: 0.03, blue: 0.03, alpha: 1)
    words.textColor = UIColor(red: 0.96, green: 0.94, blue: 0.91, alpha: 1)
    words.font = .preferredFont(forTextStyle: .title3)
    words.numberOfLines = 0
    words.textAlignment = .center
    words.text = Self.says[0]
    button.setTitle(Self.says[1], for: .normal)
    button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
    button.tintColor = .white
    button.backgroundColor = UIColor(red: 1, green: 0.23, blue: 0.13, alpha: 1)
    button.layer.cornerRadius = 12
    button.isHidden = true
    button.addTarget(self, action: #selector(leave), for: .touchUpInside)
    let stack = UIStackView(arrangedSubviews: [words, button])
    stack.axis = .vertical
    stack.spacing = 28
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
      button.heightAnchor.constraint(equalToConstant: 50),
    ])
    take()
  }

  @objc private func leave() { extensionContext?.completeRequest(returningItems: nil) }

  private func take() {
    let all = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
    guard let box = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.cheepsoft.PerfectCam")?.appendingPathComponent("arrivals") else { return done(0, all.count) }
    try? FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
    let group = DispatchGroup(), lock = NSLock()
    var moved = 0
    for p in all {
      guard let type = [UTType.movie, UTType.image].first(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) else { continue }
      group.enter()
      // The file is only there until this block returns.
      p.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
        defer { group.leave() }
        guard let url = url else { return }
        // Written under another name first, so the app never meets half a file.
        let to = box.appendingPathComponent(UUID().uuidString).appendingPathExtension(url.pathExtension)
        let half = to.appendingPathExtension("part")
        guard (try? FileManager.default.copyItem(at: url, to: half)) != nil, (try? FileManager.default.moveItem(at: half, to: to)) != nil else {
          try? FileManager.default.removeItem(at: half)
          return
        }
        lock.lock()
        moved += 1
        lock.unlock()
      }
    }
    group.notify(queue: .main) { self.done(moved, all.count) }
  }

  private func done(_ moved: Int, _ sent: Int) {
    button.isHidden = false
    if moved == 0 {
      words.text = Self.says[2]
    } else if moved < sent {
      words.text = String(format: Self.says[3], moved, sent)
    } else {
      words.text = Self.says[4]
    }
  }
}
