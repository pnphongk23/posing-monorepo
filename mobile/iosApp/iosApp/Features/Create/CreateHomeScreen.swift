import SwiftUI

/// The Create tab's home. Filled in by the next step; this keeps the shell routable on its own.
struct CreateHomeScreen: View {
    var body: some View {
        Text("Create")
            .font(AP.Font.display)
            .foregroundStyle(AP.Color.primaryText)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(AP.Space.space16)
            .background(AP.Color.background)
            .neoHiddenNavigationBar()
    }
}
