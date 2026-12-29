import UIKit
import UniformTypeIdentifiers

/// "Share to Hiện": leaves the files in the folder both parts of the app can read. Hiện picks them up when it opens.
final class ShareViewController: UIViewController {
  /// Moving, done, unreadable, some moved, all moved: in the first language of the phone that Hiện speaks.
  private static let says = Locale.preferredLanguages.lazy.compactMap { tongues[String($0.prefix { $0 != "-" })] }.first ?? tongues["en"]!
  private static let tongues = [
    "en": ["Moving to Hiện", "Done", "Hiện can't read this file.", "%1$d of %2$d files moved. Open Hiện to develop them.", "Moved to Hiện. Open the app to develop."],
    "vi": ["Đang chuyển sang Hiện", "Xong", "Hiện không đọc được tệp này.", "Đã chuyển %1$d trên %2$d tệp. Mở Hiện để tráng.", "Đã chuyển sang Hiện. Mở ứng dụng để tráng."],
    "ar": ["جارٍ النقل إلى Hiện", "تم", "لا يستطيع Hiện قراءة هذا الملف.", "نُقل %1$d من %2$d من الملفات. افتح Hiện لتحميضها.", "تم النقل إلى Hiện. افتح التطبيق للتحميض."],
    "de": ["Wird an Hiện übergeben", "Fertig", "Hiện kann diese Datei nicht lesen.", "%1$d von %2$d Dateien übergeben. Öffne Hiện, um sie zu entwickeln.", "An Hiện übergeben. Öffne die App zum Entwickeln."],
    "es": ["Pasando a Hiện", "Listo", "Hiện no puede leer este archivo.", "Se pasaron %1$d de %2$d archivos. Abre Hiện para revelarlos.", "Ya está en Hiện. Abre la app para revelar."],
    "fr": ["Transfert vers Hiện", "Terminé", "Hiện ne peut pas lire ce fichier.", "%1$d fichiers sur %2$d transférés. Ouvrez Hiện pour les développer.", "Transféré vers Hiện. Ouvrez l’app pour développer."],
    "hi": ["Hiện में भेजा जा रहा है", "हो गया", "Hiện यह फ़ाइल नहीं पढ़ सकता।", "%2$d में से %1$d फ़ाइलें पहुँचीं। डेवलप करने के लिए Hiện खोलें।", "Hiện में पहुँच गया। डेवलप करने के लिए ऐप खोलें।"],
    "id": ["Memindahkan ke Hiện", "Selesai", "Hiện tidak dapat membaca file ini.", "%1$d dari %2$d file dipindahkan. Buka Hiện untuk mencucinya.", "Sudah di Hiện. Buka aplikasi untuk mencuci."],
    "it": ["Trasferimento in Hiện", "Fine", "Hiện non riesce a leggere questo file.", "Trasferiti %1$d file su %2$d. Apri Hiện per svilupparli.", "Trasferito in Hiện. Apri l’app per sviluppare."],
    "ja": ["Hiệnに送っています", "完了", "Hiệnはこのファイルを読み込めません。", "%2$d件中%1$d件を送りました。Hiệnを開いて現像してください。", "Hiệnに送りました。アプリを開いて現像してください。"],
    "ko": ["Hiện으로 옮기는 중", "완료", "Hiện에서 이 파일을 읽을 수 없습니다.", "파일 %2$d개 중 %1$d개를 옮겼습니다. Hiện을 열어 현상하세요.", "Hiện으로 옮겼습니다. 앱을 열어 현상하세요."],
    "my": ["Hiện သို့ ရွှေ့နေသည်", "ပြီးပြီ", "Hiện က ဤဖိုင်ကို မဖတ်နိုင်ပါ။", "ဖိုင် %2$d ခုအနက် %1$d ခု ရွှေ့ပြီးပါပြီ။ ဖလင်ဆေးရန် Hiện ကို ဖွင့်ပါ။", "Hiện သို့ ရွှေ့ပြီးပါပြီ။ ဖလင်ဆေးရန် အက်ပ်ကို ဖွင့်ပါ။"],
    "pt": ["Enviando para o Hiện", "Concluído", "O Hiện não consegue ler este arquivo.", "%1$d de %2$d arquivos enviados. Abra o Hiện para revelá-los.", "Enviado para o Hiện. Abra o app para revelar."],
    "ru": ["Передача в Hiện", "Готово", "Hiện не может прочитать этот файл.", "Передано файлов: %1$d из %2$d. Откройте Hiện, чтобы проявить их.", "Передано в Hiện. Откройте приложение, чтобы проявить."],
    "th": ["กำลังย้ายไปที่ Hiện", "เสร็จสิ้น", "Hiện อ่านไฟล์นี้ไม่ได้", "ย้ายแล้ว %1$d จาก %2$d ไฟล์ เปิด Hiện เพื่อล้างฟิล์ม", "ย้ายไปที่ Hiện แล้ว เปิดแอปเพื่อล้างฟิล์ม"],
    "tr": ["Hiện’e aktarılıyor", "Bitti", "Hiện bu dosyayı okuyamıyor.", "%2$d dosyadan %1$d tanesi aktarıldı. Banyo etmek için Hiện’i aç.", "Hiện’e aktarıldı. Banyo etmek için uygulamayı aç."],
    "zh": ["正在移到 Hiện", "完成", "Hiện 无法读取此文件。", "已移动 %2$d 个文件中的 %1$d 个。打开 Hiện 即可冲洗。", "已移到 Hiện。打开应用即可冲洗。"],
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
    guard let box = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.app.hienlab.hien")?.appendingPathComponent("arrivals") else { return done(0, all.count) }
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
