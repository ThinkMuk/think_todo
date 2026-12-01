import SwiftUI

/// 관리 목록 둘이 같이 쓰는 모양.
enum ManageListStyle {
  /// 행 좌우 안쪽 여백 16(선택 면이 좌우로 8 더 나오는 `ListRowFrame`의 부모 여백 조건 8 이상).
  static var rowInsets: EdgeInsets {
    EdgeInsets(top: 0, leading: DesignTokens.Space.md, bottom: 0, trailing: DesignTokens.Space.md)
  }
}

/// 관리 목록이 비었을 때의 안내. 글자 색과 글꼴만 새 토큰이고 문구는 그대로다.
struct ManageEmptyState: View {
  let title: String
  let systemImage: String

  var body: some View {
    ContentUnavailableView {
      Label {
        Text(title)
          .font(DesignTokens.Typography.heading)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
      } icon: {
        Image(systemName: systemImage)
          .foregroundStyle(DesignTokens.Palette.textMuted)
      }
    }
  }
}
