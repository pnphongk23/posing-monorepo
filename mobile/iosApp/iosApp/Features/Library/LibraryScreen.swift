import SwiftUI

/// The Library tab's root. Filled in by a later step; this keeps the shell routable on its own.
struct LibraryScreen: View {
    var body: some View {
        Text("Library")
            .font(AP.Font.display)
            .foregroundStyle(AP.Color.primaryText)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(AP.Space.space16)
            .background(AP.Color.background)
            .neoHiddenNavigationBar()
    }
}
