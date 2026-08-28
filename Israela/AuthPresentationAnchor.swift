import SwiftUI
import UIKit

/// שומר UIViewController יציב להצגת reCAPTCHA של Firebase Phone Auth.
final class AuthPresentationAnchor {
    static let shared = AuthPresentationAnchor()
    weak var viewController: UIViewController?

    private init() {}
}

/// חלון ייעודי להצגת reCAPTCHA — SwiftUI NavigationStack לא תמיד מאפשר modal.
@MainActor
final class AuthRecaptchaPresenter {
    static let shared = AuthRecaptchaPresenter()

    private var presentationWindow: UIWindow?

    private init() {}

    @discardableResult
    func prepareForPresentation() -> UIViewController? {
        ensureWindow()
        presentationWindow?.makeKeyAndVisible()
        return presentationWindow?.rootViewController
    }

    private func ensureWindow() {
        if presentationWindow?.rootViewController != nil {
            presentationWindow?.isHidden = false
            return
        }

        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first else {
            return
        }

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.backgroundColor = .clear
        window.isHidden = false

        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        window.rootViewController = controller
        presentationWindow = window
    }
}

struct AuthPresentationAnchorView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        DispatchQueue.main.async {
            AuthPresentationAnchor.shared.viewController = controller
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        DispatchQueue.main.async {
            AuthPresentationAnchor.shared.viewController = uiViewController
        }
    }
}
