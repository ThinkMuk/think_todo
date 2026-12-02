#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 채용 칸: 머리(이름, 최근 3일 · IT, 새로 고침), 시작일로 묶은 공고 목록, 아래 줄(자소설닷컴 열기, 사람인 제공).
  /// 키 없음·키 틀림·한도·빈 목록·실패는 목록 자리에 안내 한 줄이 들어선다. 공고를 누르면 브라우저로 연다(`FeedLink.openable`만).
  /// 자소설닷컴 단추는 모든 상태에서 보인다. 앱은 자소설닷컴에 요청을 보내지 않고, 누르면 브라우저로 열 뿐이다.
  struct JobsColumn: View {
    let screens: AppScreens
    let onOpenSettings: () -> Void

    @Environment(\.openURL) private var openURL

    private var model: JobsModel { screens.feeds.jobs }

    var body: some View {
      let now = screens.clock()
      let status = model.status
      let groups = model.groups
      let shape = JobsColumnText.body(for: status, hasGroups: !groups.isEmpty)
      VStack(spacing: 0) {
        FeedCardHeader(name: JobsColumnText.name, detail: JobsColumnText.subtitle) {
          if JobsColumnText.offersRefresh(status) {
            IconButton(systemName: "arrow.clockwise", accessibilityLabel: "\(JobsColumnText.name) 새로 고침") {
              refresh()
            }
            .disabled(model.state.isLoading)
          }
        }
        switch shape {
        case .placeholder:
          FeedPlaceholderLines()
        case .list:
          list(groups: groups, status: status, now: now)
        case .messageOnly:
          message(status: status)
        }
        footer(showsProvider: JobsColumnText.showsProvider(shape))
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .macBox()
      .accessibilityElement(children: .contain)
      .accessibilityLabel(JobsColumnText.name)
    }

    private func list(groups: [JobGroup], status: JobsModel.Status, now: Date) -> some View {
      VStack(spacing: 0) {
        if let banner = JobsColumnText.banner(for: status) {
          FeedStaleBanner(
            text: banner,
            retryName: JobsColumnText.action(for: status) == .retry ? "\(JobsColumnText.name) \(FeedCardText.retryTitle)" : nil,
            onRetry: refresh)
        }
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(groups) { group in
              JobGroupHeader(label: group.label, count: group.postings.count)
              ForEach(group.postings) { posting in
                JobRow(posting: posting, now: now)
              }
            }
          }
        }
      }
    }

    @ViewBuilder
    private func message(status: JobsModel.Status) -> some View {
      let text = JobsColumnText.message(for: status) ?? ""
      switch JobsColumnText.action(for: status) {
      case .openSettings:
        FeedCardMessage(
          text: text, actionName: JobsColumnText.openSettings, actionTitle: JobsColumnText.openSettings,
          onAction: onOpenSettings)
      case .retry:
        FeedCardMessage(
          text: text, actionName: "\(JobsColumnText.name) \(FeedCardText.retryTitle)", onAction: refresh)
      case .none:
        FeedCardMessage(text: text, actionName: nil, onAction: {})
      }
    }

    private func footer(showsProvider: Bool) -> some View {
      HStack(spacing: DesignTokens.Space.xs) {
        FeedLinkButton(
          title: JobsColumnText.jasoseolTitle, symbol: "arrow.up.right", accessibilityName: JobsColumnText.jasoseolName
        ) {
          openURL(JobsColumnText.jasoseolURL)
        }
        Spacer(minLength: 0)
        if showsProvider {
          Text(JobsColumnText.provider)
            .font(DesignTokens.Typography.micro)
            .foregroundStyle(DesignTokens.Palette.textMuted)
        }
      }
      .padding(.horizontal, DesignTokens.Space.sm)
      .padding(.vertical, 2)
      .overlay(alignment: .top) { Hairline() }
    }

    private func refresh() {
      Task { await model.refresh(now: screens.clock()) }
    }
  }
#endif
