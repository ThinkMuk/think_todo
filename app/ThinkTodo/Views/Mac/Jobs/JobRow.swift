#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 묶음 머리: 이름("오늘 시작")과 건수. 이름은 머리글로 읽힌다.
  struct JobGroupHeader: View {
    let label: String
    let count: Int

    var body: some View {
      HStack(spacing: DesignTokens.Space.xxs) {
        Text(verbatim: label)
          .font(DesignTokens.Typography.micro)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .accessibilityAddTraits(.isHeader)
        Text(verbatim: "\(count)")
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textMuted)
          .accessibilityLabel("\(count)건")
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, DesignTokens.Space.sm)
      .padding(.top, DesignTokens.Space.xs)
      .padding(.bottom, 2)
    }
  }

  /// 공고 한 줄: 회사, 제목(두 줄까지), 딱지(직무, 경력)와 오른쪽의 마감 글자. 누르면 공고를 브라우저로 연다.
  /// 회사·제목은 바깥에서 온 글이라 `verbatim`으로 그려 형식 기호를 해석하지 않는다.
  struct JobRow: View {
    let posting: JobPosting
    let now: Date

    @Environment(\.openURL) private var openURL

    var body: some View {
      let url = FeedLink.openable(posting.url)
      let closing = JobText.closing(posting.closing, now: now)
      Button {
        if let url { openURL(url) }
      } label: {
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: posting.company)
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(DesignTokens.Palette.textSecondary)
            .lineLimit(1)
          Text(verbatim: posting.title)
            .font(DesignTokens.Typography.bodyStrong)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
          HStack(spacing: 6) {
            ForEach(Array(JobsColumnText.tags(posting).enumerated()), id: \.offset) { _, tag in
              JobTag(text: tag)
            }
            Spacer(minLength: DesignTokens.Space.xxs)
            Text(verbatim: closing)
              .font(DesignTokens.Typography.micro)
              .foregroundStyle(closingColor)
              .lineLimit(1)
              .fixedSize()
          }
          .padding(.top, 3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.Space.sm)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .hoverHighlight(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(url == nil)
      .overlay(alignment: .top) { Hairline() }
      .accessibilityLabel(JobsColumnText.rowLabel(posting, closing: closing))
      .accessibilityHint(JobsColumnText.opensInBrowser)
    }

    /// 날짜가 있는 마감만 눈에 띄게 한다. 상시·수시·채용 시는 차분한 색이다.
    private var closingColor: Color {
      if case .date = posting.closing { return DesignTokens.Palette.highlight }
      return DesignTokens.Palette.textSecondary
    }
  }

  /// 공고 딱지(직무, 경력): 옅은 바탕의 작은 글.
  private struct JobTag: View {
    let text: String

    var body: some View {
      Text(verbatim: text)
        .font(DesignTokens.Typography.caption)
        .foregroundStyle(DesignTokens.Palette.textSecondary)
        .lineLimit(1)
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(DesignTokens.Palette.raised, in: RoundedRectangle(cornerRadius: 5))
    }
  }
#endif
