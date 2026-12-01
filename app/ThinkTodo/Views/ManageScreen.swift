import SwiftUI

/// 관리 탭의 첫 화면: 카테고리와 루틴 두 줄. 각 목록은 이 스택 안으로 밀려 들어간다.
struct ManageScreen: View {
  let manage: ManageViewModel

  init(manage: ManageViewModel) {
    self.manage = manage
  }

  var body: some View {
    List {
      NavigationLink {
        CategoryListView(model: manage)
      } label: {
        Label("카테고리", systemImage: "folder")
      }
      .listRowBackground(DesignTokens.Palette.canvas)

      NavigationLink {
        RoutineListView(model: manage)
      } label: {
        Label("루틴", systemImage: "repeat")
      }
      .listRowBackground(DesignTokens.Palette.canvas)
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    .navigationTitle("관리")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
