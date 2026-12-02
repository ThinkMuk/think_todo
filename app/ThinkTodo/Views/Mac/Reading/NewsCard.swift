#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 읽을거리 카드 한 장(Hacker News, GeekNews). 머리(이름·받은 때·새로 고침·열기)와 글 목록, 상태별 안내로 이뤄진다.
  /// 글을 누르면 브라우저로 연다. 열 수 있는 주소(`FeedLink.openable`)만 연다.
  struct NewsCard: View {
    let screens: AppScreens
    let model: NewsFeedModel

    @Environment(\.openURL) private var openURL

    private var spokenName: String { FeedCardText.spokenName(model.source) }

    var body: some View {
      let now = screens.clock()
      VStack(spacing: 0) {
        FeedCardHeader(
          name: FeedCardText.name(model.source),
          detail: FeedCardText.fetched(at: model.state.fetchedAt, status: model.status, now: now)
        ) {
          IconButton(systemName: "arrow.clockwise", accessibilityLabel: "\(spokenName) 새로 고침") { refresh() }
            .disabled(model.state.isLoading)
          FeedLinkButton(
            title: "열기", symbol: "arrow.up.right", accessibilityName: "\(spokenName) 열기"
          ) {
            if let url = FeedLink.openable(FeedCardText.homeURL(model.source)) { openURL(url) }
          }
        }
        switch FeedCardText.body(for: model.status) {
        case .placeholder:
          FeedPlaceholderLines()
        case .list:
          list(now: now)
        case .messageOnly:
          FeedCardMessage(
            text: FeedCardText.message(for: model.status, empty: FeedCardText.emptyNews) ?? "",
            actionName: FeedCardText.offersRetry(model.status) ? "\(spokenName) \(FeedCardText.retryTitle)" : nil,
            onAction: refresh)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .macBox()
      .accessibilityElement(children: .contain)
      .accessibilityLabel(spokenName)
    }

    private func list(now: Date) -> some View {
      VStack(spacing: 0) {
        if model.status == .staleFailed {
          FeedStaleBanner(
            text: FeedCardText.message(for: .staleFailed, empty: "") ?? "",
            retryName: "\(spokenName) \(FeedCardText.retryTitle)", onRetry: refresh)
        }
        ScrollView {
          VStack(spacing: 0) {
            ForEach(model.items.prefix(NewsFeedModel.itemLimit)) { item in
              NewsRow(item: item, now: now)
            }
          }
        }
      }
    }

    private func refresh() {
      Task { await model.refresh(now: screens.clock()) }
    }
  }

  /// 글 한 줄: 제목(두 줄까지)과 작은 글. 누르면 그 글을 브라우저로 연다. 갤러리도 이 행을 그대로 그린다.
  struct NewsRow: View {
    let item: FeedItem
    let now: Date

    @Environment(\.openURL) private var openURL

    var body: some View {
      let url = FeedLink.openable(item.url)
      let meta = FeedText.meta(item, now: now)
      Button {
        if let url { openURL(url) }
      } label: {
        VStack(alignment: .leading, spacing: 1) {
          Text(item.title)
            .font(DesignTokens.Typography.body)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
          if !meta.isEmpty {
            Text(meta)
              .font(DesignTokens.Typography.caption)
              .foregroundStyle(DesignTokens.Palette.textMuted)
              .lineLimit(1)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.Space.sm)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .hoverHighlight(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(url == nil)
      .overlay(alignment: .top) { Hairline() }
      .accessibilityLabel(meta.isEmpty ? item.title : "\(item.title), \(meta)")
      .accessibilityHint("브라우저에서 엽니다")
    }
  }
#endif
