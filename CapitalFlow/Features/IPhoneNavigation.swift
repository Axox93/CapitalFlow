import SwiftUI

struct IPhoneBackNavigation: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    var enabled = true
    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
        content.navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Retour", systemImage: "chevron.left") { dismiss() }
                        .accessibilityIdentifier("navigation.back")
                }
            }
            .background(InteractiveBackGesture().frame(width: 0, height: 0))
            .presentationDragIndicator(.visible)
        } else { content }
    }
}
extension View {
    func iPhoneBackNavigation(enabled: Bool = true) -> some View { modifier(IPhoneBackNavigation(enabled: enabled)) }
}

// Keep UIKit's interactive, cancellable edge swipe when using an explicit back button.
// UIKit performs the pop, so SwiftUI and its navigation state stay in sync.
private struct InteractiveBackGesture: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.enableGesture() }
    @MainActor final class Controller: UIViewController, UIGestureRecognizerDelegate {
        private weak var installedGesture: UIGestureRecognizer?
        private weak var originalDelegate: (any UIGestureRecognizerDelegate)?
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); enableGesture() }
        func enableGesture() {
            guard let navigationController, let gesture = navigationController.interactivePopGestureRecognizer else { return }
            if gesture.delegate !== self { originalDelegate = gesture.delegate; installedGesture = gesture; gesture.delegate = self }
            gesture.isEnabled = navigationController.viewControllers.count > 1
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let navigationController else { return false }
            return navigationController.viewControllers.count > 1 && navigationController.transitionCoordinator == nil
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if let gesture = installedGesture, gesture.delegate === self { gesture.delegate = originalDelegate }
        }
    }
}
