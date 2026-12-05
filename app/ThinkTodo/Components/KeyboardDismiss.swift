#if os(iOS)
  import SwiftUI
  import UIKit

  /// 입력칸이 있는 iOS 화면의 스크롤 틀. 빈 곳을 누르면 키보드가 내려가고, 끌어도 내려간다(`.interactively`).
  /// 탭은 내용 전체(조상)에 건다. 그래서 `Button`처럼 자기 탭을 가진 자식과 `UnderlineField`·`MemoField` 여백의 포커스 탭이 먼저 받고,
  /// 그 밖의 곳(카드 안 빈 여백, 내용 아래 빈 영역)만 이 탭이 받아 키보드를 내린다.
  /// 내용이 화면보다 짧아도 뷰포트를 채우게 해서(`minHeight`, 위쪽 정렬) 내용 아래 빈 영역도 탭을 받는다.
  /// 내용의 여백(`.padding`)은 쓰는 쪽이 내용에 이미 걸어 두어야 한다: 틀이 높이를 늘리는 자리는 그 바깥이다.
  struct KeyboardDismissScrollView<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
      self.content = content()
    }

    var body: some View {
      GeometryReader { viewport in
        ScrollView {
          content
            .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture { Self.dismissKeyboard() }
        }
        .scrollDismissesKeyboard(.interactively)
      }
    }

    /// 지금 포커스를 가진 입력칸에서 포커스를 빼 키보드를 내린다(포커스가 없으면 아무 일도 없다).
    private static func dismissKeyboard() {
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
  }
#endif
