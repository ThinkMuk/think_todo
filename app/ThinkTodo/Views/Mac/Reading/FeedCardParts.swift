#if os(macOS)
  import SwiftUI

  /// 카드 머리 한 줄: 이름(머리글)과 작은 글이 왼쪽, 단추들이 오른쪽.
  struct FeedCardHeader<Trailing: View>: View {
    private let name: String
    private let detail: String
    private let trailing: Trailing

    init(name: String, detail: String, @ViewBuilder trailing: () -> Trailing) {
      self.name = name
      self.detail = detail
      self.trailing = trailing()
    }

    var body: some View {
      HStack(spacing: DesignTokens.Space.xs) {
        Text(name)
          .font(DesignTokens.Typography.heading)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .lineLimit(1)
          .fixedSize()
          .accessibilityAddTraits(.isHeader)
        if !detail.isEmpty {
          Text(detail)
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(DesignTokens.Palette.textMuted)
            .lineLimit(1)
        }
        Spacer(minLength: DesignTokens.Space.xs)
        trailing
      }
      // 오른쪽 아이콘 단추는 자기 누름 영역(32)을 가져 가장자리 여백을 줄인다. 단추가 없는 머리(키 없음)도 같은 높이로 맞춘다.
      .frame(minHeight: DesignTokens.Size.hitTarget)
      .padding(.leading, DesignTokens.Space.sm)
      .padding(.trailing, DesignTokens.Space.xs)
      .padding(.vertical, 2)
    }
  }

  /// 카드 안의 글자 단추("열기 ↗", "답 보기 ▾", "다시 시도"). 화살표는 모양일 뿐이라 접근성 이름에는 넣지 않는다.
  struct FeedLinkButton: View {
    let title: String
    var symbol: String?
    var accent = DesignTokens.Palette.brandBright
    let accessibilityName: String
    let action: () -> Void

    var body: some View {
      Button(action: action) {
        HStack(spacing: DesignTokens.Space.xxs) {
          Text(title)
          if let symbol {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
          }
        }
        .font(DesignTokens.Typography.label)
        .foregroundStyle(accent)
        .frame(minHeight: DesignTokens.Size.controlCompact)
        .contentShape(Rectangle())
        .hoverHighlight(
          RoundedRectangle(cornerRadius: DesignTokens.Radius.chip),
          insets: EdgeInsets(top: 0, leading: -6, bottom: 0, trailing: -6))
      }
      .buttonStyle(.plain)
      .accessibilityLabel(accessibilityName)
    }
  }

  /// 작은 두 갈래 스위치(`[백엔드 | 프론트엔드]`). 고른 쪽에 선택 특성이 붙는다.
  /// 카드 색조 위에서도 보이게 바탕은 글자색을 옅게 깐 것이다.
  struct FeedSegmentedSwitch<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let title: (Option) -> String
    let onSelect: (Option) -> Void

    var body: some View {
      HStack(spacing: 0) {
        ForEach(options, id: \.self) { option in
          let isSelected = option == selection
          Button {
            onSelect(option)
          } label: {
            Text(title(option))
              .font(DesignTokens.Typography.label)
              .foregroundStyle(
                isSelected ? DesignTokens.Palette.textPrimary : DesignTokens.Palette.textSecondary
              )
              .lineLimit(1)
              .padding(.horizontal, DesignTokens.Space.xs)
              .frame(minHeight: 26)
              .background(
                isSelected ? DesignTokens.Palette.textPrimary.opacity(0.14) : .clear,
                in: RoundedRectangle(cornerRadius: 6)
              )
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(title(option))
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
      }
      .padding(2)
      .background(
        DesignTokens.Palette.textPrimary.opacity(0.07),
        in: RoundedRectangle(cornerRadius: DesignTokens.Radius.chip))
    }
  }

  /// 받는 중인 카드 본문: 흐린 줄 세 개.
  struct FeedPlaceholderLines: View {
    /// 줄마다 끝을 다르게 비워 글처럼 보이게 한다.
    private let trailingGaps: [CGFloat] = [0, 36, 90]

    var body: some View {
      VStack(spacing: 0) {
        ForEach(Array(trailingGaps.enumerated()), id: \.offset) { _, gap in
          RoundedRectangle(cornerRadius: 5)
            .fill(DesignTokens.Palette.raised)
            .frame(height: 10)
            .padding(.trailing, gap)
            .padding(.horizontal, DesignTokens.Space.sm)
            .padding(.vertical, 10)
        }
        Spacer(minLength: 0)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("불러오는 중")
    }
  }

  /// 안내 한 줄과(있으면) 단추 하나. 목록 없이 이 안내만 보이는 상태(실패, 빈 목록, 키 없음)에 쓴다.
  /// 단추는 기본이 "다시 시도"이고, 채용 칸의 키 문제는 "설정 열기"를 준다.
  struct FeedCardMessage: View {
    let text: String
    /// 단추의 접근성 이름. nil이면 단추를 두지 않는다.
    let actionName: String?
    var actionTitle = FeedCardText.retryTitle
    let onAction: () -> Void

    var body: some View {
      VStack(spacing: DesignTokens.Space.xs) {
        Text(text)
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .multilineTextAlignment(.center)
        if let actionName {
          Button(actionTitle, action: onAction)
            .buttonStyle(.app(.secondary, size: .compact))
            .accessibilityLabel(actionName)
        }
      }
      .padding(DesignTokens.Space.md)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  /// 저장해 둔 목록 위의 안내 줄: 새로 받지 못했다는 말과(있으면) 다시 시도.
  struct FeedStaleBanner: View {
    let text: String
    /// 다시 시도 단추의 접근성 이름. nil이면 단추를 두지 않는다(한도 안내처럼 다시 해도 소용없을 때).
    let retryName: String?
    let onRetry: () -> Void

    var body: some View {
      HStack(spacing: DesignTokens.Space.xs) {
        Text(text)
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .lineLimit(2)
        Spacer(minLength: DesignTokens.Space.xs)
        if let retryName {
          FeedLinkButton(title: FeedCardText.retryTitle, accessibilityName: retryName, action: onRetry)
        }
      }
      // 단추가 없으면 글자만이라 위아래 여백을 준다(단추는 자기 높이가 있다).
      .padding(.vertical, retryName == nil ? 5 : 0)
      .padding(.horizontal, DesignTokens.Space.xs)
      .background(DesignTokens.Palette.raised, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.chip))
      .padding(.horizontal, DesignTokens.Space.sm)
      .padding(.bottom, DesignTokens.Space.xxs)
    }
  }
#endif
