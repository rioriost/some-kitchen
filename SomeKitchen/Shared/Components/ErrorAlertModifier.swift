import Foundation
import SwiftUI

public struct PresentedError: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let title: String
    public let message: String
    public let recoverySuggestion: String?

    public init(
        id: UUID = UUID(),
        title: String = "エラーが発生しました",
        message: String,
        recoverySuggestion: String? = nil
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.recoverySuggestion = recoverySuggestion
    }

    public init(
        error: any Error,
        title: String = "エラーが発生しました",
        fallbackMessage: String = "処理中に予期しないエラーが発生しました。",
        fallbackRecovery: String? = "時間をおいて再度お試しください。"
    ) {
        self.id = UUID()
        self.title = title
        if let localized = error as? any LocalizedError {
            let localizedMessage = localized.errorDescription?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.message = localizedMessage.isEmpty ? fallbackMessage : localizedMessage
            let recovery = localized.recoverySuggestion?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            self.recoverySuggestion = (recovery?.isEmpty == false) ? recovery : fallbackRecovery
        } else {
            let description = error.localizedDescription
                .trimmingCharacters(in: .whitespacesAndNewlines)
            self.message = description.isEmpty ? fallbackMessage : description
            self.recoverySuggestion = fallbackRecovery
        }
    }

    public var fullMessage: String {
        if let recoverySuggestion, !recoverySuggestion.isEmpty {
            return "\(message)\n\n\(recoverySuggestion)"
        }
        return message
    }
}

private struct ErrorAlertModifier: ViewModifier {
    @Binding var presentedError: PresentedError?

    func body(content: Content) -> some View {
        content.alert(
            presentedError?.title ?? "エラーが発生しました",
            isPresented: Binding(
                get: { presentedError != nil },
                set: { isPresented in
                    if !isPresented {
                        presentedError = nil
                    }
                }
            ),
            presenting: presentedError
        ) { _ in
            Button("OK", role: .cancel) {
                presentedError = nil
            }
        } message: { error in
            Text(error.fullMessage)
        }
    }
}

public extension View {
    func errorAlert(_ presentedError: Binding<PresentedError?>) -> some View {
        modifier(ErrorAlertModifier(presentedError: presentedError))
    }
}
