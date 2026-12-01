import SwiftUI
import ThinkTodoCore

/// 오늘 할 루틴 후보 한 줄. "한다"는 그 날의 할 일로 만들고, "건너뛴다"는 그 날에만 하지 않는다.
struct CandidateRow: View {
  let routine: Routine
  let onAccept: () -> Void
  let onSkip: () -> Void

  var body: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      Text(routine.title)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button("한다", action: onAccept)
        .foregroundStyle(DesignTokens.Palette.brandBright)
      Button("건너뛴다", action: onSkip)
        .foregroundStyle(Color.secondary)
    }
    // 목록 행 전체가 눌리지 않고 두 버튼만 눌리게 한다.
    .buttonStyle(.borderless)
  }
}
