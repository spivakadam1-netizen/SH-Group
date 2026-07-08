import SwiftUI

/// שדה להזנת קוד בן 6 ספרות — אימות שהמייל אמיתי.
struct SixDigitCodeField: View {
    @Binding var code: String

    var body: some View {
        VStack(spacing: 10) {
            TextField("000000", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .multilineTextAlignment(.center)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .tracking(8)
                .textFieldStyle(.roundedBorder)
                .environment(\.layoutDirection, .leftToRight)
                .onChange(of: code) { newValue in
                    let digits = AuthValidation.normalizedSixDigitCode(newValue)
                    if digits != code {
                        code = digits
                    }
                }

            Text("הזן/י 6 ספרות מהמייל")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
