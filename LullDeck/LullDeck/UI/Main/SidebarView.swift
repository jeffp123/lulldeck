import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var navigator = model.navigator
        List(selection: $navigator.sidebar) {
            Text("LULLDECK")
                .font(.system(.caption, design: .monospaced).weight(.bold))
                .tracking(3)
                .foregroundStyle(Color.lullAmber)
                .selectionDisabled()
                .padding(.bottom, 6)
            Label("Search", systemImage: "magnifyingglass")
                .tag(SidebarItem.search)
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
    }
}
