import SwiftUI

struct RootView: View {
    @ObservedObject var model: AppModel
    @State private var tab = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                ConsoleView(model: model)
                    .tabItem { Label("消耗", systemImage: "bolt.fill") }
                    .tag(0)

                NodesView(model: model)
                    .tabItem { Label("节点", systemImage: "square.stack.3d.up.fill") }
                    .tag(1)

                SettingsView(model: model)
                    .tabItem { Label("设置", systemImage: "gearshape.fill") }
                    .tag(2)
            }
            .tint(Theme.azure)

            if let toast = model.toast {
                ToastBanner(text: toast)
                    .padding(.bottom, 78)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { model.dismissToast() }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.toast)
        .task { model.bootstrap() }
    }
}
