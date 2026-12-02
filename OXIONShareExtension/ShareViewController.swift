import UIKit
import SwiftUI

/// Точка входа расширения «Поделиться». iOS создаёт этот контроллер поверх приложения-источника
/// (Safari, Фото, Файлы, Telegram…), основное приложение OXION при этом не запускается.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .black
        // смахнуть лист вниз нельзя: выход только через «Отмена» или «Готово», чтобы не потерять файлы на полпути
        isModalInPresentation = true

        model.context = extensionContext
        let host = UIHostingController(rootView: ShareRootView(model: model))
        host.view.backgroundColor = .black
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        model.start(items)
    }
}
