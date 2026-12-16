import UIKit

@main
final class MobileApp: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = MobileScene.self
        return config
    }
}

final class MobileScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let editor = PocketEditor()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        self.window = window
        window.overrideUserInterfaceStyle = .dark
        window.tintColor = Ink.accent
        window.rootViewController = editor
        window.makeKeyAndVisible()
        self.scene(scene, openURLContexts: options.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if !contexts.isEmpty { editor.importFiles(contexts.map(\.url)) }
    }
}

func L(_ key: String) -> String { Bundle.main.localizedString(forKey: key, value: NSLocalizedString(key, comment: ""), table: "Mobile") }

enum Ink {
    static let ground = UIColor(white: 0.069, alpha: 1)
    static let panel = UIColor(white: 0.128, alpha: 1)
    static let control = UIColor(white: 0.195, alpha: 1)
    static let dim = UIColor(white: 0.72, alpha: 1)
    static let accent = UIColor(red: 0.91, green: 0.68, blue: 0.52, alpha: 1)
    static let brown = UIColor(red: 0.51, green: 0.36, blue: 0.28, alpha: 1)
}

func textLabel(_ title: String = "", _ size: CGFloat = 14, weight: UIFont.Weight = .medium,
               ink: UIColor = .white, digits: Bool = false) -> UILabel {
    let label = UILabel()
    label.font = digits ? .monospacedDigitSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
    label.textColor = ink
    label.text = title
    label.adjustsFontSizeToFitWidth = true
    label.minimumScaleFactor = 0.75
    return label
}

func actionButton(_ title: String, _ icon: String?, visible: Bool = false,
                  action: @escaping () -> Void = {}) -> UIButton {
    let b = UIButton(type: .system)
    b.accessibilityLabel = title
    b.tintColor = .white
    if let icon {
        b.setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
    }
    if visible || icon == nil { b.setTitle(title, for: .normal) }
    b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
    b.titleLabel?.adjustsFontSizeToFitWidth = true
    b.titleLabel?.minimumScaleFactor = 0.7
    b.addAction(UIAction { _ in action() }, for: .touchUpInside)
    return b
}

extension UIView {
    func rounded(_ radius: CGFloat = 10, _ color: UIColor = Ink.control) {
        backgroundColor = color
        layer.cornerRadius = radius
        layer.cornerCurve = .continuous
    }
}
