#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 왼쪽 사이드바(면 없이 canvas 위). 오늘 머리, 차오르는 원, 밀린 일 줄, 작은 달력, 이번 주 카테고리.
  /// 내용이 창 높이를 넘으면 사이드바만 세로로 스크롤한다. 오늘 머리·원·밀린 일은 고른 날이 아니라 항상 실제 오늘의 상태다.
  struct MacSidebar: View {
    let screens: AppScreens
    @Binding var filter: CategoryFilter
    let onPick: (CalendarDate) -> Void

    /// 오늘 머리의 큰 날짜 숫자 크기(설계 4.2절).
    private static let bigDateSize: CGFloat = 44

    private var today: CalendarDate { screens.todayDate }
    private var briefing: TodayBriefing { screens.today.briefing }

    var body: some View {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Space.lg) {
          todayHead
          progress
          if briefing.overdueCount > 0 { overdueLine }
          MiniMonthView(model: screens.month, today: today, picked: screens.picked.date, onPick: onPick)
          categories
        }
        .padding(.horizontal, DesignTokens.Space.md)
        .padding(.vertical, DesignTokens.Space.sm)
      }
      .scrollContentBackground(.hidden)
    }

    // MARK: 오늘 머리

    /// 큰 날짜(두 자리)와 "오늘", "2026년 12월 · 화요일". 누르면 고른 날이 오늘로 돌아온다.
    private var todayHead: some View {
      Button {
        onPick(today)
      } label: {
        HStack(alignment: .center, spacing: DesignTokens.Space.sm) {
          Text(String(format: "%02d", today.day))
            .font(.system(size: Self.bigDateSize, weight: .light, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(DesignTokens.Palette.textPrimary)
          VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
            Text("오늘")
              .font(DesignTokens.Typography.heading)
              .foregroundStyle(DesignTokens.Palette.textPrimary)
            Text("\(today.koreanText(.dateTime.year().month())) · \(MacText.weekday(today))")
              .font(DesignTokens.Typography.caption)
              .foregroundStyle(DesignTokens.Palette.textSecondary)
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("오늘, \(MacText.fullDay(today))")
      .accessibilityHint("고른 날을 오늘로 돌립니다")
    }

    /// 차오르는 원, "2 / 7 완료", 그 아래 브리핑 문장.
    private var progress: some View {
      HStack(alignment: .center, spacing: DesignTokens.Space.sm) {
        FillingCircle(done: briefing.doneCount, total: briefing.totalCount)
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          Text(briefing.totalCount > 0 ? "\(briefing.doneCount) / \(briefing.totalCount) 완료" : "할 일 없음")
            .font(DesignTokens.Typography.bodyStrong)
            .monospacedDigit()
            .foregroundStyle(DesignTokens.Palette.textPrimary)
          Text(briefing.message)
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(DesignTokens.Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
      }
      .accessibilityElement(children: .combine)
    }

    /// 밀린 일 줄. 누르면 고른 날이 오늘로 가서 밀린 일 묶음(넓은 창은 곁 칸)이 보인다.
    private var overdueLine: some View {
      Button {
        onPick(today)
      } label: {
        Text("밀린 일 \(briefing.overdueCount)개")
          .font(DesignTokens.Typography.label)
          .foregroundStyle(DesignTokens.Palette.highlight)
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint("오늘로 이동합니다")
    }

    // MARK: 이번 주 카테고리

    /// "전체 N"과 카테고리별 줄. 개수는 보이는 주의 할 일 수(끝낸 것 포함)다. 한 줄을 고르면 거르기가 걸린다.
    private var categories: some View {
      let summary = screens.week.summary(filter: filter)
      return VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        Text("이번 주 카테고리")
          .font(DesignTokens.Typography.micro)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .padding(.bottom, DesignTokens.Space.xxs)
          .accessibilityAddTraits(.isHeader)
        categoryRow(name: "전체", colorHex: nil, count: summary.totalCount, target: .all, isAll: true)
        ForEach(summary.categories) { item in
          categoryRow(name: item.name, colorHex: item.colorHex, count: item.count, target: item.filter, isAll: false)
        }
      }
    }

    private func categoryRow(name: String, colorHex: String?, count: Int, target: CategoryFilter, isAll: Bool)
      -> some View
    {
      let isSelected = filter == target
      return Button {
        filter = target
      } label: {
        HStack(spacing: DesignTokens.Space.xs) {
          // "전체"의 점은 글자색, 카테고리는 그 색(읽히게 보정한 값)이다.
          Circle()
            .fill(
              isAll
                ? DesignTokens.Palette.textPrimary
                : DesignTokens.categoryMarkColor(forHex: colorHex, on: DesignTokens.Palette.Hex.canvas)
            )
            .frame(width: 8, height: 8)
          Text(name)
            .font(DesignTokens.Typography.body)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
            .lineLimit(1)
          Spacer(minLength: DesignTokens.Space.xs)
          Text("\(count)")
            .font(DesignTokens.Typography.caption)
            .monospacedDigit()
            .foregroundStyle(DesignTokens.Palette.textSecondary)
        }
        .padding(.horizontal, DesignTokens.Space.sm)
        .frame(minHeight: DesignTokens.Size.controlMedium)
        .background {
          RoundedRectangle(cornerRadius: DesignTokens.Radius.control)
            .fill(isSelected ? DesignTokens.Palette.selectedFill : Color.clear)
        }
        .hoverHighlight(isEnabled: !isSelected)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(name)
      .accessibilityValue("\(count)개")
      .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
  }
#endif
