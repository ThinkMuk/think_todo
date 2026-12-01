#if os(iOS)
  import SwiftUI
  import ThinkTodoCore

  /// 아이폰에서 빠른 메모 본문(`QuickMemoForm`)을 담는 시트. 오늘 탭 머리의 `+`와 잠금화면·홈 화면 위젯의 `thinktodo://add`가 연다.
  /// 이 껍데기는 시트 모양만 맡는다: 안쪽 내용 높이에 맞춘 높이, 바탕, 모서리, 손잡이 숨김. 적는 일과 닫힘 규칙, 적던 글을 지키는 일은 본문이 한다.
  /// 닫는 요청(`onClose`)은 시트를 내리는 것이다.
  struct QuickMemoSheet: View {
    /// 오늘 탭의 뷰모델. 오늘 날짜의 할 일이 들어가고, 카테고리 칩 목록도 여기서 읽는다.
    let model: DayViewModel
    /// 열어 달라는 요청이 올 때마다 바뀌는 값(`PhoneRoot`가 올린다). 바뀌면 입력에 포커스를 준다. 이미 열려 있을 때 또 와도 다시 포커스를 받는다.
    let focusToken: Int
    /// 추가한 뒤 닫을지(`+`는 이어 적기, 딥링크는 하나 적고 닫힘).
    let closeRule: QuickMemoCloseRule

    /// 높이를 재기 전에 쓰는 값. 안쪽 내용이 정해지면 잰 값으로 바뀐다.
    private static let fallbackHeight: CGFloat = 224

    @Environment(\.dismiss) private var dismiss

    @State private var contentHeight = QuickMemoSheet.fallbackHeight

    var body: some View {
      QuickMemoForm(model: model, focusToken: focusToken, closeRule: closeRule, onClose: { dismiss() })
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .top)
        .background {
          GeometryReader { proxy in
            Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
          }
        }
        .onPreferenceChange(ContentHeightKey.self) { if $0 > 0 { contentHeight = $0 } }
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(contentHeight)])
        .presentationBackground(DesignTokens.Palette.surface)
        .presentationCornerRadius(DesignTokens.Radius.sheet)
        .presentationDragIndicator(.hidden)
    }
  }

  /// 시트 안쪽 내용의 높이. 이 높이에 맞춰 시트 높이(`presentationDetents`)를 정한다.
  private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
      value = max(value, nextValue())
    }
  }
#endif
