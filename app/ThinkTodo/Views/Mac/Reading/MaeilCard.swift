#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 매일메일 카드의 갈래별 색조(바탕, 테두리, 글 강조). 갤러리도 이 값을 쓴다.
  struct MaeilTint {
    let fill: Color
    let line: Color
    let accent: Color

    init(_ track: MaeilTrack) {
      switch track {
      case .backend:
        fill = DesignTokens.Palette.maeilBackendFill
        line = DesignTokens.Palette.maeilBackendLine
        accent = DesignTokens.Palette.maeilBackendAccent
      case .frontend:
        fill = DesignTokens.Palette.maeilFrontendFill
        line = DesignTokens.Palette.maeilFrontendLine
        accent = DesignTokens.Palette.maeilFrontendAccent
      }
    }
  }

  /// 매일메일 카드: 갈래 스위치, 오늘의 질문, 답 펼치기, 원문 열기. 갈래마다 카드 색조가 다르다.
  /// 답은 카드 안에서 펼치고, 길면 그 안에서 스크롤한다.
  struct MaeilCard: View {
    let screens: AppScreens
    let model: MaeilMailModel

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsAnswer = false

    private var spokenName: String { FeedCardText.maeilName }

    var body: some View {
      let now = screens.clock()
      let tint = MaeilTint(model.track)
      VStack(spacing: 0) {
        FeedCardHeader(
          name: FeedCardText.maeilName,
          detail: FeedCardText.fetched(
            at: model.answer.fetchedAt ?? model.toc.fetchedAt, status: model.status, now: now)
        ) {
          FeedSegmentedSwitch(options: MaeilTrack.allCases, selection: model.track, title: \.label) { track in
            Task { await model.select(track, today: screens.todayDate, now: screens.clock()) }
          }
        }
        switch FeedCardText.body(for: model.status) {
        case .placeholder:
          FeedPlaceholderLines()
        case .list:
          list(tint: tint)
        case .messageOnly:
          FeedCardMessage(
            text: FeedCardText.message(for: model.status, empty: FeedCardText.emptyMaeil) ?? "",
            actionName: FeedCardText.offersRetry(model.status) ? "\(spokenName) \(FeedCardText.retryTitle)" : nil,
            onAction: refresh)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .macBox(fill: tint.fill, line: tint.line)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.track)
      .accessibilityElement(children: .contain)
      .accessibilityLabel(spokenName)
      // 갈래를 바꾸면 다른 질문이라 펼친 답은 접는다.
      .onChange(of: model.track) { _, _ in showsAnswer = false }
    }

    @ViewBuilder
    private func list(tint: MaeilTint) -> some View {
      if let question = model.question {
        VStack(alignment: .leading, spacing: 0) {
          if model.status == .staleFailed {
            FeedStaleBanner(
              text: FeedCardText.message(for: .staleFailed, empty: "") ?? "",
              retryName: "\(spokenName) \(FeedCardText.retryTitle)", onRetry: refresh)
          }
          Text(FeedCardText.maeilKicker(model.track))
            .font(DesignTokens.Typography.micro)
            .foregroundStyle(tint.accent)
            .padding(.horizontal, DesignTokens.Space.sm)
          Text(question.title)
            .font(DesignTokens.Typography.leadStrong)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
            .lineLimit(showsAnswer ? 2 : 4)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, DesignTokens.Space.sm)
            .padding(.top, DesignTokens.Space.xxs)
          if showsAnswer {
            ScrollView { MaeilAnswerView(blocks: model.blocks) }
              .overlay(alignment: .top) { Hairline() }
              .padding(.horizontal, DesignTokens.Space.sm)
              .padding(.top, DesignTokens.Space.xs)
          }
          Spacer(minLength: 0)
          footer(question: question, tint: tint)
        }
      }
    }

    private func footer(question: MaeilQuestion, tint: MaeilTint) -> some View {
      HStack(spacing: DesignTokens.Space.sm) {
        FeedLinkButton(
          title: FeedCardText.answerToggle(isOpen: showsAnswer), symbol: showsAnswer ? "chevron.up" : "chevron.down",
          accent: tint.accent, accessibilityName: FeedCardText.answerToggle(isOpen: showsAnswer)
        ) {
          showsAnswer.toggle()
        }
        FeedLinkButton(
          title: FeedCardText.openSource, symbol: "arrow.up.right", accent: tint.accent,
          accessibilityName: FeedCardText.openSource
        ) {
          if let url = FeedLink.openable(model.track.sourcePageURL(number: question.number)) { openURL(url) }
        }
        Spacer(minLength: 0)
        IconButton(systemName: "arrow.clockwise", accessibilityLabel: "\(spokenName) 새로 고침") { refresh() }
          .disabled(model.toc.isLoading || model.answer.isLoading)
      }
      .padding(.leading, DesignTokens.Space.sm)
      .padding(.trailing, DesignTokens.Space.xs)
      .padding(.bottom, 2)
    }

    private func refresh() {
      Task { await model.refresh(today: screens.todayDate, now: screens.clock()) }
    }
  }

  /// 답 본문(제목, 문단, 목록, 코드). 마크다운 기호는 이미 걷어 낸 덩어리를 그린다.
  private struct MaeilAnswerView: View {
    let blocks: [MaeilBlock]

    var body: some View {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
          switch block {
          case .heading(_, let text):
            Text(text)
              .font(DesignTokens.Typography.bodyStrong)
              .foregroundStyle(DesignTokens.Palette.textPrimary)
          case .paragraph(let text):
            Text(text)
              .font(DesignTokens.Typography.body)
              .foregroundStyle(DesignTokens.Palette.textPrimary)
          case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
              ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Space.xxs) {
                  Text(ordered ? "\(index + 1)." : "•")
                    .foregroundStyle(DesignTokens.Palette.textSecondary)
                  Text(item)
                    .foregroundStyle(DesignTokens.Palette.textPrimary)
                }
                .font(DesignTokens.Typography.body)
              }
            }
          case .code(let text):
            Text(text)
              .font(.system(size: 11, design: .monospaced))
              .foregroundStyle(DesignTokens.Palette.textSecondary)
              .padding(DesignTokens.Space.xs)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(DesignTokens.Palette.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, DesignTokens.Space.xs)
    }
  }
#endif
