import SwiftUI

/// 저장소를 열지 못했을 때 크래시 대신 보이는 화면.
struct StartupErrorView: View {
  let error: any Error
  var storePath: String?

  var body: some View {
    ContentUnavailableView {
      Label("저장소를 열지 못했어요", systemImage: "exclamationmark.triangle")
        .font(DesignTokens.Typography.title)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
    } description: {
      VStack(spacing: DesignTokens.Space.xs) {
        Text(String(describing: error))
          .font(DesignTokens.Typography.body)
        if let storePath {
          Text(storePath)
            .font(DesignTokens.Typography.caption)
            .textSelection(.enabled)
        }
      }
      .foregroundStyle(DesignTokens.Palette.textSecondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
  }
}
