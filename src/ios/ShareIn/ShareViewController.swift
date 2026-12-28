import UIKit
import UniformTypeIdentifiers

/// "Share to Hiện": leaves the files in the folder both parts of the app can read. Hiện picks them up when it opens.
final class ShareViewController: UIViewController {
  private let words = UILabel()
  private let button = UIButton(type: .system)

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor(red: 0.09, green: 0.03, blue: 0.03, alpha: 1)
    words.textColor = UIColor(red: 0.96, green: 0.94, blue: 0.91, alpha: 1)
    words.font = .preferredFont(forTextStyle: .title3)
    words.numberOfLines = 0
    words.textAlignment = .center
    words.text = "Moving to Hiện"
    button.setTitle("Done", for: .normal)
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
      words.text = "Hiện can't read this file."
    } else if moved < sent {
      words.text = "\(moved) of \(sent) files moved. Open Hiện to develop them."
    } else {
      words.text = "Moved to Hiện. Open the app to develop."
    }
  }
}
