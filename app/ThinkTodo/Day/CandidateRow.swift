import SwiftUI
import ThinkTodoCore

/// 오늘 아직 받아들이지 않은 루틴 후보 한 줄. 제목과, 오른쪽에 오늘은 쉬기·오늘 할 일에 추가 아이콘 버튼.
/// 모양은 `ComponentGallery`의 루틴 후보 행과 같다.
struct CandidateRow: View {
  let routine: Routine
  let onAccept: () -> Void
  let onSkip: () -> Void

  var body: some View {
    ListRowFrame {
      Image(systemName: "repeat")
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textMuted)
        .frame(width: DesignTokens.Size.hitTarget)
        .accessibilityHidden(true)
    } content: {
      Text(routine.title)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .lineLimit(2)
    } trailing: {
      HStack(spacing: DesignTokens.Space.xxs) {
        IconButton(.routineSkip, perform: onSkip)
        IconButton(.routineAdd, tone: .brand, perform: onAccept)
      }
    }
  }
}
