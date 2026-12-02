import SwiftUI

/// 관리 목록 둘이 같이 쓰는 모양.
enum ManageListStyle {
  /// 맥에서 관리 화면 내용이 칸이 넓어도 퍼지지 않게 두는 최대 폭. 설정 화면과 목록 화면이 같은 값을 쓴다.
  static let maxContentWidth: CGFloat = 560

  /// 행 좌우 안쪽 여백(터치 16, 맥 모달 20). 선택 면이 좌우로 8 더 나오는 `ListRowFrame`의 부모 여백 조건 8 이상이다.
  static var rowInsets: EdgeInsets {
    #if os(macOS)
      let inset = DesignTokens.Space.lg
    #else
      let inset = DesignTokens.Space.md
    #endif
    return EdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset)
  }
}

#if os(macOS)
  extension View {
    /// 맥 모달 안의 목록: 아래 여백 20을 스크롤 내용에 주고, `revealId`의 줄이 있으면 그 줄이 보이게 스크롤한다(편집에서 돌아올 때).
    func manageModalScroll(revealing revealId: UUID?) -> some View {
      modifier(ManageModalScroll(revealId: revealId))
    }
  }

  private struct ManageModalScroll: ViewModifier {
    let revealId: UUID?

    func body(content: Content) -> some View {
      ScrollViewReader { proxy in
        content
          .contentMargins(.bottom, MacModal.sideInset, for: .scrollContent)
          .task {
            guard let revealId else { return }
            await Task.yield()
            proxy.scrollTo(revealId)
          }
      }
    }
  }
#endif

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
