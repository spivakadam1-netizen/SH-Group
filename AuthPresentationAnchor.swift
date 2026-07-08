import SwiftUI
import UIKit

/// שומר UIViewController יציב להצגת reCAPTCHA של Firebase Phone Auth.
final class AuthPresentationAnchor {
    static let shared = AuthPresentationAnchor()
    weak var viewController: UIViewController?

    private init() {}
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
