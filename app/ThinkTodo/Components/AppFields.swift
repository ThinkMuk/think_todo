import SwiftUI

/// 한 줄 입력 + 추가 버튼(할 일 추가용). raised 면, 높이 54, 모서리 Radius.control. 빈 입력(공백뿐)이면 버튼 비활성.
/// `focus`를 주면 쓰는 쪽이 입력칸의 포커스를 읽고 바꾼다(추가한 뒤 키보드를 그대로 두는 데 쓴다). 안 주면 포커스는 시스템에 맡긴다.
/// `onSubmit`은 입력을 지우지 않는다. 지우는 일은 추가가 성공했는지 아는 쪽이 한다.
/// `onBlankSubmit`을 주면 빈 입력으로 return을 눌렀을 때 불린다(섹션 안의 입력 줄이 이것으로 스스로 닫힌다). 안 주면 아무 일도 없다.
struct QuickAddField: View {
  private let placeholder: String
  @Binding private var text: String
  private let focus: FocusState<Bool>.Binding?
  private let onSubmit: () -> Void
  private let onBlankSubmit: (() -> Void)?

  init(
    _ placeholder: String = "할 일 추가", text: Binding<String>, focus: FocusState<Bool>.Binding? = nil,
    onBlankSubmit: (() -> Void)? = nil, onSubmit: @escaping () -> Void
  ) {
    self.placeholder = placeholder
    _text = text
    self.focus = focus
    self.onBlankSubmit = onBlankSubmit
    self.onSubmit = onSubmit
  }

  /// 공백뿐인 입력도 비어 있는 것으로 본다. 제목 규칙의 검사가 아니라 빈 입력 무시다.
  private var isBlank: Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      TextField(placeholder, text: $text, prompt: prompt(placeholder))
        .textFieldStyle(.plain)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .tint(DesignTokens.Palette.brandBright)
        .submitLabel(.done)
        .onSubmit(submit)
        .modifier(OptionalFocus(focus: focus))
      Button(action: submit) {
        Image(systemName: AppAction.add.symbolName)
          // 36 원 안에 들어가야 하므로 글자 크기 설정을 따르지 않는 고정 크기다.
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(isBlank ? DesignTokens.Palette.textMuted : DesignTokens.Palette.onBrand)
          .frame(width: DesignTokens.Size.controlCompact, height: DesignTokens.Size.controlCompact)
          .background(isBlank ? DesignTokens.Palette.line : DesignTokens.Palette.brand, in: Circle())
          .frame(width: DesignTokens.Size.hitTarget, height: DesignTokens.Size.hitTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(isBlank)
      .accessibilityLabel(AppAction.add.accessibilityLabel)
    }
    // 오른쪽 끝의 44 터치 영역 안에서 36 원이 위아래 여백과 같은 간격(9)으로 앉게 한다.
    .padding(.leading, DesignTokens.Space.md)
    .padding(.trailing, 5)
    .frame(minHeight: DesignTokens.Size.controlLarge)
    .background(DesignTokens.Palette.raised, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
  }

  private func submit() {
    guard !isBlank else {
      onBlankSubmit?()
      return
    }
    onSubmit()
  }
}

/// `QuickAddField`의 포커스 바인딩이 있을 때만 `focused`를 건다(`focused`는 바인딩이 꼭 있어야 한다).
private struct OptionalFocus: ViewModifier {
  let focus: FocusState<Bool>.Binding?

  @ViewBuilder
  func body(content: Content) -> some View {
    if let focus {
      content.focused(focus)
    } else {
      content
    }
  }
}

/// 밑줄형 한 줄 입력(제목·이름용). 밑줄 lineStrong 1pt, 포커스면 brandBright 2pt.
/// `isSecure`면 입력을 점으로 가린다(키·비밀번호용). 키보드 종류·자동 대문자·자동 고침·`onSubmit`은 쓰는 쪽이 바깥에서 건다.
struct UnderlineField: View {
  private let placeholder: String
  @Binding private var text: String
  /// 입력을 점으로 가리는지(테스트가 확인한다).
  let isSecure: Bool

  @FocusState private var isFocused: Bool

  init(_ placeholder: String, text: Binding<String>, isSecure: Bool = false) {
    self.placeholder = placeholder
    _text = text
    self.isSecure = isSecure
  }

  var body: some View {
    VStack(spacing: 0) {
      input
        .textFieldStyle(.plain)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .tint(DesignTokens.Palette.brandBright)
        .focused($isFocused)
        .padding(.vertical, DesignTokens.Space.sm)
        .frame(minHeight: DesignTokens.Size.hitTarget)
      // 줄이 1pt에서 2pt로 바뀌어도 아래 칸 높이가 흔들리지 않게 2pt 자리를 늘 잡아 둔다.
      Rectangle()
        .fill(isFocused ? DesignTokens.Palette.brandBright : DesignTokens.Palette.lineStrong)
        .frame(height: isFocused ? 2 : 1)
        .frame(height: 2, alignment: .bottom)
    }
    // 입력칸 바깥의 빈 자리를 눌러도 포커스가 가도록 뒤에 깐 층에만 탭을 받는다. 입력칸은 앞에 있어 커서 위치를 그대로 받는다.
    .background {
      Color.clear
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }
  }

  @ViewBuilder
  private var input: some View {
    if isSecure {
      SecureField(placeholder, text: $text, prompt: prompt(placeholder))
    } else {
      TextField(placeholder, text: $text, prompt: prompt(placeholder))
    }
  }
}

/// 여러 줄 입력(메모). raised 면, 최소 `minLines`줄, 모서리 Radius.control.
struct MemoField: View {
  private let placeholder: String
  @Binding private var text: String
  private let minLines: Int

  @FocusState private var isFocused: Bool

  init(_ placeholder: String = "메모", text: Binding<String>, minLines: Int = 3) {
    self.placeholder = placeholder
    _text = text
    self.minLines = minLines
  }

  var body: some View {
    TextField(placeholder, text: $text, prompt: prompt(placeholder), axis: .vertical)
      .textFieldStyle(.plain)
      .font(DesignTokens.Typography.body)
      .foregroundStyle(DesignTokens.Palette.textPrimary)
      .tint(DesignTokens.Palette.brandBright)
      .lineLimit(minLines...)
      .focused($isFocused)
      .padding(DesignTokens.Space.md)
      .frame(maxWidth: .infinity, alignment: .topLeading)
      // 안쪽 여백 같은 빈 자리를 눌러도 포커스가 가도록 면에만 탭을 받는다. 입력칸은 앞에 있어 커서 위치를 그대로 받는다.
      .background {
        RoundedRectangle(cornerRadius: DesignTokens.Radius.control)
          .fill(DesignTokens.Palette.raised)
          .contentShape(Rectangle())
          .onTapGesture { isFocused = true }
      }
  }
}

/// 자리 표시 글자는 textMuted로 칠한다.
private func prompt(_ placeholder: String) -> Text {
  Text(placeholder).foregroundStyle(DesignTokens.Palette.textMuted)
}
