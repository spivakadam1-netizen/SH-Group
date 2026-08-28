import SwiftUI

/// שדה להזנת קוד בן 6 ספרות — 6 אפסים במרכז כרמז, ספרות משמאל לימין.
struct SixDigitCodeField: View {
    @Binding var code: String
    var showsHint = true

    private let digitFont = Font.system(size: 32, weight: .bold, design: .rounded)
    private let digitTracking: CGFloat = 12

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                if code.isEmpty {
                    Text("0 0 0 0 0 0")
                        .font(digitFont)
                        .foregroundStyle(Color(.placeholderText))
                        .tracking(digitTracking)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .allowsHitTesting(false)
                }

                TextField("", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .font(digitFont)
                    .tracking(digitTracking)
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.roundedBorder)
                    .environment(\.layoutDirection, .leftToRight)
                    .foregroundStyle(Color.black)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .onChange(of: code) { newValue in
                let digits = AuthValidation.normalizedSixDigitCode(newValue)
                if digits != code {
                    code = digits
                }
            }

            if showsHint {
                Text("הזן/י 6 ספרות מהמייל")
                    .font(.caption)
                    .appHebrewSecondaryText()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
            }
        }
    }
}
