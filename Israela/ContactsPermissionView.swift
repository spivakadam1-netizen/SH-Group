import SwiftUI

struct ContactsPermissionView: View {

    @EnvironmentObject private var contactsManager: ContactsPermissionManager

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Image(systemName: "person.2.crop.square.stack.fill")
                    .font(.system(size: 62, weight: .bold))
                    .foregroundStyle(AppBrand.deepBlue)

                Text("חברים בישראלה")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.navy)
                    .multilineTextAlignment(.center)

                Text(contactsManager.statusMessage)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)

                Button {
                    contactsManager.requestAccess()
                } label: {
                    if contactsManager.isRequestingAccess {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                    } else {
                        Label(
                            contactsManager.canAskForAccess ? "אשר גישה לאנשי קשר" : "פתח הגדרות",
                            systemImage: contactsManager.canAskForAccess ? "person.crop.circle.badge.checkmark" : "gearshape.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(AppBrand.deepBlue)
                .disabled(contactsManager.isRequestingAccess)

                Spacer(minLength: 0)
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBrand.page)
            .navigationTitle("אנשי קשר")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                contactsManager.refreshAuthorizationStatus()
            }
        }
    }
}

#Preview {
    ContactsPermissionView()
        .environmentObject(ContactsPermissionManager())
}

