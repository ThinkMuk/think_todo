#if os(macOS)
  import SwiftUI

  /// 관리 화면(카테고리, 루틴, 설정)을 보드 패널 자리에 끼우는 틀. 위에 보드로 돌아가는 줄이 있고, 아래는 화면이다.
  ///
  /// 화면의 제목과 추가 버튼을 창 툴바가 아니라 이 패널 안에 둔다. 창 툴바에 올리면 제목 막대가 생겨
  /// 위 막대가 아래로 밀리고 창 제목이 화면마다 바뀐다(설계 6.8절). 추가 버튼은 "보드로" 줄 오른쪽에 있고,
  /// 눌리면 `addToken`을 올려 화면이 새 항목 편집을 연다.
  struct MacManagePane<Content: View>: View {
    /// 추가 버튼의 접근성 이름("카테고리 추가"). 없으면 버튼을 그리지 않는다(설정).
    let addLabel: String?
    /// 목록 화면을 설정 화면처럼 가운데의 좁은 폭에 둔다. 설정은 안에서 스스로 정하므로 끈다.
    let limitsWidth: Bool
    let onBack: () -> Void
    /// 화면. 인자는 추가 버튼이 올리는 값이다.
    @ViewBuilder let content: (_ addToken: Int) -> Content

    @State private var addToken = 0

    var body: some View {
      VStack(alignment: .leading, spacing: 0) {
        header
        NavigationStack {
          content(addToken)
            .frame(maxWidth: limitsWidth ? ManageListStyle.maxContentWidth : .infinity)
            .frame(maxWidth: .infinity)
        }
        // 폭을 줄인 화면의 양옆도 같은 바탕이어야 해서, 화면 바깥에서 바탕을 깐다.
        .background(DesignTokens.Palette.canvas)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sheet))
        .padding(.horizontal, DesignTokens.Space.md)
        .padding(.bottom, DesignTokens.Space.md)
      }
    }

    /// 높이를 추가 버튼의 클릭 영역에 맞춰 두어, 버튼이 없는 설정과 있는 목록이 같은 자리에서 시작한다.
    private var header: some View {
      HStack(spacing: DesignTokens.Space.sm) {
        Button(action: onBack) {
          Label("보드로", systemImage: "chevron.left")
        }
        .buttonStyle(.app(.plain, size: .compact))
        Spacer(minLength: 0)
        if let addLabel {
          IconButton(systemName: AppAction.add.symbolName, accessibilityLabel: addLabel) { addToken += 1 }
        }
      }
      .frame(minHeight: DesignTokens.Size.hitTarget)
      .padding(.horizontal, DesignTokens.Space.md)
    }
  }
#endif
