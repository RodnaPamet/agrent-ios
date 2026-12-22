import SwiftUI
import UIKit

/// What the app switcher shows of a signed-in session: the page colour and
/// the leaf, not the farm, a conversation or a scanned document.
///
/// iOS photographs the screen as the app goes to the background and keeps the
/// picture on disk for the switcher.
///
/// ── A window, not a SwiftUI overlay ──
///
/// An overlay on the root draws UNDER every sheet, and documents, the
/// conversation composer and the exports are sheets. A window above the
/// alerts covers them all and touches none of them: nothing is dismissed and
/// what was being typed is still there. It never becomes the key window, so
/// whatever looks that up (`PresentedSheets`, the sign-in's anchor) finds the
/// app's own.
///
/// ── Only on `didEnterBackground` ──
///
/// Not on `inactive`, which is also Face ID, a passkey, Control Centre, a
/// permission alert and a call banner: a cover there would flash over the app
/// in the middle of them. The photo picker and the system's sign-in sheet do
/// not background the app either.
///
/// Added synchronously in the notification, because the picture is taken when
/// the handlers return. Taken off by EITHER of the two notifications of a
/// return, so a cover cannot outlive one that did not arrive.
///
/// Not observed on a phone yet: `PARITY.md` lists the check.
@MainActor
final class AppSwitcherCover: NSObject {
    /// The stored identity answers without waiting on anything, offline too.
    static let shared = AppSwitcherCover(signedIn: { SessionIdentity.shared.userID != nil })

    private let signedIn: () -> Bool
    private var covers: [ObjectIdentifier: UIWindow] = [:]
    private var installed = false

    init(signedIn: @escaping () -> Bool) {
        self.signedIn = signedIn
        super.init()
    }

    func install() {
        guard !installed else { return }
        installed = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(left(_:)),
                           name: UIScene.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(returned(_:)),
                           name: UIScene.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(returned(_:)),
                           name: UIScene.didActivateNotification, object: nil)
    }

    func isCovering(_ scene: UIWindowScene) -> Bool { covers[ObjectIdentifier(scene)] != nil }

    @objc private func left(_ note: Notification) {
        if let scene = note.object as? UIWindowScene { cover(scene) }
    }

    @objc private func returned(_ note: Notification) {
        if let scene = note.object as? UIWindowScene { uncover(scene) }
    }

    func cover(_ scene: UIWindowScene) {
        guard signedIn(), !isCovering(scene) else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        // «Тема» is set on the app's own window (`preferredColorScheme`).
        window.overrideUserInterfaceStyle = scene.windows.first?.overrideUserInterfaceStyle ?? .unspecified
        window.rootViewController = AppSwitcherCoverController()
        window.isHidden = false
        covers[ObjectIdentifier(scene)] = window
    }

    func uncover(_ scene: UIWindowScene) {
        guard let window = covers.removeValue(forKey: ObjectIdentifier(scene)) else { return }
        window.isHidden = true
        window.windowScene = nil
    }
}

/// Plain UIKit, so it is drawn in the same pass that adds the window.
private final class AppSwitcherCoverController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Palette.Surface.page)
        let leaf = UIImageView(image: UIImage(systemName: "leaf.circle.fill"))
        leaf.tintColor = UIColor(Palette.accent)
        leaf.contentMode = .scaleAspectFit
        leaf.isAccessibilityElement = false
        leaf.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(leaf)
        NSLayoutConstraint.activate([
            leaf.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            leaf.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            leaf.widthAnchor.constraint(equalToConstant: 72),
            leaf.heightAnchor.constraint(equalToConstant: 72),
        ])
    }
}
