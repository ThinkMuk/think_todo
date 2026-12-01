#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 넓은 창의 맨 오른쪽 곁 칸(고른 할 일이 없을 때): 밀린 일 카드와 루틴 후보 카드.
  /// 좁은 창에서는 이 둘이 고른 날 칸 안의 묶음으로 들어가므로(`MacLayout.showsOverdueInPicked`) 이 칸은 넓은 창에서만 그려진다.
  /// 밀린 일은 고른 날과 상관없이 실제 오늘의 것이다. 후보는 고른 날의 것이다.
  struct MacAsideColumn: View {
    let screens: AppScreens
    /// 사이드바가 건 카테고리 거르기. 후보 카드만 따른다(밀린 일은 오늘 전체의 상태라 거르지 않는다).
    var filter = CategoryFilter.all
    @Binding var selection: MacSelection?

    private var overdue: [TodayBriefing.Row] { screens.today.briefing.overdue }
    private var candidates: [Routine] {
      filter.apply(to: screens.picked.snapshot.candidates, categories: screens.picked.categories)
    }

    var body: some View {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
          overdueCard
          if !candidates.isEmpty { candidateCard }
        }
        .padding(DesignTokens.Space.md)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func title(_ text: String, tint: Color) -> some View {
      Text(text)
        .font(DesignTokens.Typography.label)
        .foregroundStyle(tint)
        .accessibilityAddTraits(.isHeader)
    }

    private var overdueCard: some View {
      SurfaceCard(.raised) {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
          if overdue.isEmpty {
            title("밀린 일", tint: DesignTokens.Palette.textSecondary)
            Text("밀린 일이 없어요")
              .font(DesignTokens.Typography.body)
              .foregroundStyle(DesignTokens.Palette.textSecondary)
          } else {
            title("밀린 일 \(overdue.count)", tint: DesignTokens.Palette.highlight)
            ForEach(overdue) { item in
              MacOverdueRow(
                model: screens.today, item: item, today: screens.todayDate, selection: $selection,
                isLast: item.id == overdue.last?.id)
            }
          }
        }
      }
    }

    private var candidateCard: some View {
      SurfaceCard(.raised) {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
          title("루틴 후보", tint: DesignTokens.Palette.textSecondary)
          ForEach(candidates) { routine in
            CandidateRow(
              routine: routine,
              onAccept: { Task { await screens.picked.accept(routine) } },
              onSkip: { Task { await screens.picked.skip(routine) } }
            )
          }
        }
      }
    }
  }
#endif
