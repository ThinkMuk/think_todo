#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 왼쪽 사이드바(canvas 위, 폭 300). 큰 날짜 머리, 진행 상자(링), 달력 상자, 주 카테고리 상자를 위에서 아래로 쌓는다.
  /// 상자 셋은 폭 276(좌우 12)이고 `macBox()`와 안쪽 여백 12를 쓴다. 내용이 창 높이를 넘으면 사이드바만 세로로 스크롤한다.
  /// 큰 날짜와 진행 상자는 고른 날이 아니라 항상 실제 오늘의 상태다.
  struct MacSidebar: View {
    let screens: AppScreens
    @Binding var filter: CategoryFilter
    let onPick: (CalendarDate) -> Void

    /// 큰 날짜 숫자 크기, 달력 칸 높이(설계 4절). 진행 링의 지름·선 굵기는 `SidebarProgressBox`가 가진다.
    private static let bigDateSize: CGFloat = 56
    private static let calendarCellHeight: CGFloat = 50

    private var today: CalendarDate { screens.todayDate }
    private var briefing: TodayBriefing { screens.today.briefing }

    var body: some View {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
          bigDate
          progressBox
          calendarBox
          categoriesBox
        }
        .padding(.horizontal, DesignTokens.Space.sm)
        .padding(.vertical, DesignTokens.Space.sm)
      }
      .scrollContentBackground(.hidden)
      // 스크롤은 되지만 막대는 그리지 않는다(막대가 늘 보이는 설정이면 사이드바와 오늘 칸 사이에 굵은 띠로 남는다).
      .scrollIndicators(.never)
    }

    /// 상자의 안쪽 여백과 틀.
    private func box<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
      content()
        .padding(DesignTokens.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .macBox()
    }

    // MARK: 큰 날짜

    /// 오늘의 큰 날짜("02"), 옆에 요일, 아래에 "2026년 12월". 누르면 고른 날이 오늘로 돌아온다.
    private var bigDate: some View {
      Button {
        onPick(today)
      } label: {
        VStack(alignment: .leading, spacing: 0) {
          HStack(alignment: .lastTextBaseline, spacing: DesignTokens.Space.xs) {
            Text(SidebarContent.bigDay(today))
              .font(.system(size: Self.bigDateSize, weight: .thin, design: .rounded))
              .monospacedDigit()
              .foregroundStyle(DesignTokens.Palette.textPrimary)
            Text(SidebarContent.weekday(today))
              .font(DesignTokens.Typography.heading)
              .foregroundStyle(DesignTokens.Palette.textPrimary)
          }
          Text(SidebarContent.yearMonth(today))
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(DesignTokens.Palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.Space.xs)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("오늘 날짜, \(MacText.fullDay(today))")
      .accessibilityHint("고른 날을 오늘로 돌립니다")
    }

    // MARK: 진행 상자

    private var progressBox: some View {
      SidebarProgressBox(
        progress: SidebarContent.ringProgress(of: screens.today.shown), doneCount: briefing.doneCount,
        totalCount: briefing.totalCount, message: screens.today.isSettled ? briefing.message : "")
    }

    // MARK: 달력 상자

    /// iOS와 같은 달력(`MonthView`)을 칸 높이만 줄여 쓴다. 날짜를 누르면 그날을 고른다.
    private var calendarBox: some View {
      box {
        MonthView(
          model: screens.month, selected: screens.picked.date, today: today, cellHeight: Self.calendarCellHeight,
          onSelect: onPick)
      }
    }

    // MARK: 주 카테고리 상자

    /// "전체 N"과 카테고리별 줄. 개수는 보이는 주의 할 일 수(끝낸 것 포함)다. 한 줄을 고르면 거르기가 걸린다.
    private var categoriesBox: some View {
      let summary = screens.week.summary(filter: filter)
      return box {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          Text(SidebarContent.categoriesTitle(weekDays: screens.week.days, today: today))
            .font(DesignTokens.Typography.label)
            .foregroundStyle(DesignTokens.Palette.textSecondary)
            .padding(.horizontal, DesignTokens.Space.xs)
            .padding(.bottom, DesignTokens.Space.xxs)
            .accessibilityAddTraits(.isHeader)
          categoryRow(name: "전체", colorHex: nil, count: summary.totalCount, target: .all, isAll: true)
          ForEach(summary.categories) { item in
            categoryRow(name: item.name, colorHex: item.colorHex, count: item.count, target: item.filter, isAll: false)
          }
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
          // "전체"의 점은 글자색, 카테고리는 그 색(상자 면 위에서 읽히게 보정한 값)이다.
          Circle()
            .fill(
              isAll
                ? DesignTokens.Palette.textPrimary
                : DesignTokens.categoryMarkColor(forHex: colorHex, on: DesignTokens.Palette.Hex.surface)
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
        .padding(.horizontal, DesignTokens.Space.xs)
        .frame(minHeight: DesignTokens.Size.controlMedium)
        .background {
          RoundedRectangle(cornerRadius: DesignTokens.Radius.control)
            .fill(isSelected ? DesignTokens.Palette.selectedFill : Color.clear)
        }
        .hoverHighlight(isEnabled: !isSelected)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(name)
      .accessibilityValue("\(count)개")
      .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
  }

  /// 진행 상자: 링(안에 끝낸 수), "2 / 9 완료", 그 아래 브리핑 문장. 링은 달력 칸과 같은 규칙의 오늘 진행이다.
  /// 폭은 부르는 쪽이 정하고, `macBox()`와 안쪽 여백 12를 쓴다. 갤러리도 이 부품을 그대로 그린다.
  struct SidebarProgressBox: View {
    let progress: DayProgress?
    let doneCount: Int
    let totalCount: Int
    let message: String

    /// 진행 링의 지름·선 굵기(설계 4절).
    private static let ringDiameter: CGFloat = 56
    private static let ringLineWidth: CGFloat = 5

    var body: some View {
      VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
        HStack(alignment: .center, spacing: DesignTokens.Space.sm) {
          ZStack {
            DayProgressRing(
              progress: progress, lineWidth: Self.ringLineWidth, background: DesignTokens.Palette.Hex.surface)
            Text("\(doneCount)")
              .font(DesignTokens.Typography.heading)
              .monospacedDigit()
              .foregroundStyle(DesignTokens.Palette.textPrimary)
          }
          .frame(width: Self.ringDiameter, height: Self.ringDiameter)
          // 안의 숫자는 옆 글("2 / 9 완료")과 같은 말이라 따로 읽지 않는다.
          .accessibilityHidden(true)
          Text(totalCount > 0 ? "\(doneCount) / \(totalCount) 완료" : "할 일 없음")
            .font(DesignTokens.Typography.bodyStrong)
            .monospacedDigit()
            .foregroundStyle(DesignTokens.Palette.textPrimary)
          Spacer(minLength: 0)
        }
        Text(message)
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(DesignTokens.Space.sm)
      .frame(maxWidth: .infinity, alignment: .leading)
      .macBox()
      .accessibilityElement(children: .combine)
    }
  }
#endif
