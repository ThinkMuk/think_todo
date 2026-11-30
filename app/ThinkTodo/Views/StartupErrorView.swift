import SwiftUI

/// 저장소를 열지 못했을 때 크래시 대신 보이는 화면.
struct StartupErrorView: View {
  let error: any Error
  var storePath: String?

  var body: some View {
    ContentUnavailableView {
      Label("저장소를 열 수 없습니다", systemImage: "exclamationmark.triangle")
    } description: {
      VStack(spacing: DesignTokens.Spacing.small) {
        Text(String(describing: error))
        if let storePath {
          Text(storePath).font(.caption).textSelection(.enabled)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.background.ignoresSafeArea() }
  }
}
