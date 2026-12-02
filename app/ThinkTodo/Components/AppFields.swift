import SwiftUI

/// 한 줄 입력 + 추가 버튼(할 일 추가용). raised 캡슐 하나(높이 터치 48, 맥 44). 빈 입력(공백뿐)이면 버튼 비활성.
/// 맥에서는 입력칸에 키보드 포커스가 있으면 캡슐 둘레에 brandBright 1.5pt 테두리가 뜬다(시스템 포커스 링 대신).
/// `leading`을 주면 캡슐 맨 왼쪽에 놓고 세로 구분선(터치 1x20, 맥 1x22)으로 입력과 나눈다(카테고리 칩 `CategoryChip`이 들어간다). 안 주면 입력이 캡슐 왼쪽 끝에서 시작한다.
/// `focus`를 주면 쓰는 쪽이 입력칸의 포커스를 읽고 바꾼다(추가한 뒤 키보드를 그대로 두는 데 쓴다). 안 주면 포커스는 시스템에 맡긴다.
/// `onSubmit`은 입력을 지우지 않는다. 지우는 일은 추가가 성공했는지 아는 쪽이 한다.
/// `onBlankSubmit`을 주면 빈 입력으로 return을 눌렀을 때 불린다(섹션 안의 입력 줄이 이것으로 스스로 닫힌다). 안 주면 아무 일도 없다.
struct QuickAddField<Leading: View>: View {
  /// 캡슐 높이. 안쪽 원이 위·아래·오른쪽에서 같은 간격으로 앉는다(터치 36 원에 6, 맥 28 원에 8).
  static var height: CGFloat { DesignTokens.Size.inputBar }
  /// 맥에서 포커스를 보이는 테두리 굵기. 빠른 메모의 입력 캡슐(`QuickMemoForm`)도 같은 굵기를 쓴다.
  static var focusBorderWidth: CGFloat { 1.5 }

  /// 칩이 있을 때 캡슐 왼쪽 끝에서 칩까지(터치 4, 맥 8).
  static var leadingInset: CGFloat {
    #if os(macOS)
      DesignTokens.Space.xs
    #else
      DesignTokens.Space.xxs
    #endif
  }

  /// 칩 뒤 세로 구분선의 높이(터치 20, 맥 22).
  static var dividerHeight: CGFloat {
    #if os(macOS)
      22
    #else
      20
    #endif
  }

  /// 칩이 있을 때 구분선과 입력 글자 사이(터치 12, 맥 14).
  static var inputLeadingAfterChip: CGFloat {
    #if os(macOS)
      14
    #else
      DesignTokens.Space.sm
    #endif
  }

  private let placeholder: String
  @Binding private var text: String
  private let focus: FocusState<Bool>.Binding?
  private let onSubmit: () -> Void
  private let onBlankSubmit: (() -> Void)?
  private let leading: Leading
  private let hasLeading: Bool
  /// 갤러리가 포커스 테두리를 정지 그림으로 보일 때만 켠다.
  private var forcedFocusBorder = false

  /// `focus`를 받지 않는 쪽에서도 맥의 포커스 테두리를 그릴 수 있게 입력칸 스스로 갖는 포커스.
  @FocusState private var ownFocus: Bool

  init(
    _ placeholder: String = "할 일 추가", text: Binding<String>, focus: FocusState<Bool>.Binding? = nil,
    onBlankSubmit: (() -> Void)? = nil, onSubmit: @escaping () -> Void, @ViewBuilder leading: () -> Leading
  ) {
    self.placeholder = placeholder
    _text = text
    self.focus = focus
    self.onBlankSubmit = onBlankSubmit
    self.onSubmit = onSubmit
    self.leading = leading()
    hasLeading = true
  }

  /// 공백뿐인 입력도 비어 있는 것으로 본다. 제목 규칙의 검사가 아니라 빈 입력 무시다.
  private var isBlank: Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  /// 포커스 테두리를 그릴지. 맥에서만(iOS에는 키보드 포커스 링이 없다).
  private var showsFocusBorder: Bool {
    #if os(macOS)
      forcedFocusBorder || (focus?.wrappedValue ?? ownFocus)
    #else
      forcedFocusBorder
    #endif
  }

  /// 포커스 테두리를 정지 그림으로 보인다(갤러리용).
  func focusBorderPreview(_ isOn: Bool = true) -> QuickAddField {
    var copy = self
    copy.forcedFocusBorder = isOn
    return copy
  }

  var body: some View {
    HStack(spacing: 0) {
      if hasLeading {
        leading
        Rectangle()
          .fill(DesignTokens.Palette.line)
          .frame(width: 1, height: Self.dividerHeight)
          .accessibilityHidden(true)
      }
      TextField(placeholder, text: $text, prompt: prompt(placeholder))
        .textFieldStyle(.plain)
        .font(DesignTokens.Typography.fixedOnMac(.callout, size: 14))
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .tint(DesignTokens.Palette.brandBright)
        .submitLabel(.done)
        .onSubmit(submit)
        .focused(focus ?? $ownFocus)
        #if os(macOS)
          // 포커스는 캡슐 테두리로 보인다. 시스템 포커스 링이 캡슐 안에 또 그려지지 않게 입력칸의 것만 끈다(버튼의 링은 그대로).
          .focusEffectDisabled()
        #endif
        .padding(.leading, hasLeading ? Self.inputLeadingAfterChip : DesignTokens.Space.md)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget, alignment: .leading)
        // 글자 줄 위아래의 빈 자리를 눌러도 포커스가 가도록 뒤에 깐 층에만 탭을 받는다. 입력칸은 앞에 있어 커서 위치를 그대로 받는다.
        .background {
          Color.clear
            .contentShape(Rectangle())
            .onTapGesture { (focus ?? $ownFocus).wrappedValue = true }
        }
      Button(action: submit) {
        Image(systemName: AppAction.add.symbolName)
          // 원 안에 들어가야 하므로 글자 크기 설정을 따르지 않는 고정 크기다.
          .font(.system(size: DesignTokens.Size.iconGlyph, weight: .medium))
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
    // 클릭·터치 영역 안에서 원이 캡슐 가장자리에서 같은 간격으로 앉게 한다(터치는 영역 여유 2 + 4, 맥은 6 + 2). 왼쪽 칩도 안쪽에서 시작한다(터치 4, 맥 8).
    .padding(.leading, hasLeading ? Self.leadingInset : 0)
    .padding(.trailing, DesignTokens.Density.current.quickAddTrailingInset)
    .frame(minHeight: Self.height)
    .background(DesignTokens.Palette.raised, in: Capsule())
    .overlay {
      if showsFocusBorder {
        Capsule().strokeBorder(DesignTokens.Palette.brandBright, lineWidth: Self.focusBorderWidth)
          .allowsHitTesting(false)
      }
    }
  }

  private func submit() {
    guard !isBlank else {
      onBlankSubmit?()
      return
    }
    onSubmit()
  }
}

extension QuickAddField where Leading == EmptyView {
  /// 왼쪽에 아무것도 없는 캡슐(섹션 안의 입력 줄).
  init(
    _ placeholder: String = "할 일 추가", text: Binding<String>, focus: FocusState<Bool>.Binding? = nil,
    onBlankSubmit: (() -> Void)? = nil, onSubmit: @escaping () -> Void
  ) {
    self.placeholder = placeholder
    _text = text
    self.focus = focus
    self.onBlankSubmit = onBlankSubmit
    self.onSubmit = onSubmit
    leading = EmptyView()
    hasLeading = false
  }
}

/// 밑줄형 한 줄 입력(제목·이름용). 밑줄 lineStrong 1pt, 포커스면 brandBright 2pt.
/// `isSecure`면 입력을 점으로 가린다(키·비밀번호용). 키보드 종류·자동 대문자·자동 고침·`onSubmit`은 쓰는 쪽이 바깥에서 건다.
/// `focus`를 주면 쓰는 쪽이 입력칸의 포커스를 읽고 바꾼다(맥 모달이 열 때 포커스를 주는 데 쓴다). 안 주면 포커스는 입력칸이 스스로 갖는다.
/// `font`는 입력 글자 모양이다(기본은 본문). 맥 할 일 상세가 제목을 한 단계 키울 때 쓴다.
struct UnderlineField: View {
  private let placeholder: String
  @Binding private var text: String
  /// 입력을 점으로 가리는지(테스트가 확인한다).
  let isSecure: Bool
  private let focus: FocusState<Bool>.Binding?
  private let font: Font

  @FocusState private var ownFocus: Bool

  init(
    _ placeholder: String, text: Binding<String>, isSecure: Bool = false, focus: FocusState<Bool>.Binding? = nil,
    font: Font = DesignTokens.Typography.body
  ) {
    self.placeholder = placeholder
    _text = text
    self.isSecure = isSecure
    self.focus = focus
    self.font = font
  }

  private var isFocused: Bool { focus?.wrappedValue ?? ownFocus }

  var body: some View {
    VStack(spacing: 0) {
      input
        .textFieldStyle(.plain)
        .font(font)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .tint(DesignTokens.Palette.brandBright)
        .focused(focus ?? $ownFocus)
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
        .onTapGesture { (focus ?? $ownFocus).wrappedValue = true }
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
/// `maxLines`를 주면 그 줄까지만 자라고 그 뒤로는 안에서 스크롤한다. 안 주면 끝없이 자란다.
/// `focus`를 주면 쓰는 쪽이 입력칸의 포커스를 읽는다(맥 모달이 열 때 다른 칸에 이미 포커스가 있는지 보는 데 쓴다). 안 주면 포커스는 입력칸이 스스로 갖는다.
/// 맥에서는 `TextEditor`로 그린다. 세로로 늘어나는 `TextField`는 맥에서 return이 제출이라 시트의 기본 단추("완료")가 눌려 닫히기 때문이다.
/// `TextEditor`(`NSTextView`)는 return을 줄바꿈으로 받는다. 저장은 기본 단추를 쓰는 쪽의 몫이다(⌘return 등).
struct MemoField: View {
  private let placeholder: String
  @Binding private var text: String
  private let minLines: Int
  private let maxLines: Int?
  private let focus: FocusState<Bool>.Binding?

  @FocusState private var ownFocus: Bool

  init(
    _ placeholder: String = "메모", text: Binding<String>, minLines: Int = 3, maxLines: Int? = nil,
    focus: FocusState<Bool>.Binding? = nil
  ) {
    self.placeholder = placeholder
    _text = text
    self.minLines = minLines
    self.maxLines = maxLines
    self.focus = focus
  }

  var body: some View {
    input
      .padding(DesignTokens.Space.md)
      .frame(maxWidth: .infinity, alignment: .topLeading)
      // 안쪽 여백 같은 빈 자리를 눌러도 포커스가 가도록 면에만 탭을 받는다. 입력칸은 앞에 있어 커서 위치를 그대로 받는다.
      .background {
        RoundedRectangle(cornerRadius: DesignTokens.Radius.control)
          .fill(DesignTokens.Palette.raised)
          .contentShape(Rectangle())
          .onTapGesture { (focus ?? $ownFocus).wrappedValue = true }
      }
  }

  #if os(macOS)
    /// 이 칸이 든 창을 키를 받은 시점에 찾으려고 칸 뒤에 깐 보이지 않는 뷰의 참조.
    @State private var anchor = MemoWindowAnchor()

    /// Shift+Tab이 보내는 "되돌림 탭" 글자(U+0019). Shift가 눌린 Tab은 글자가 `\t`가 아니라 이것으로 오므로 `.tab`만으로는 안 걸린다.
    private static let backTab = KeyEquivalent("\u{19}")

    /// 숨긴 `Text`가 칸의 높이(`minLines`줄부터 `maxLines`줄까지)를 정하고, `TextEditor`와 자리 표시 글자는 그 위에 겹친다.
    /// `TextEditor`는 받은 높이를 다 차지하려 해서 내버려 두면 늘 최대 높이로 서기 때문이다.
    /// 최소 높이는 글에 빈 줄을 붙여 채우지 않고 `minLines`줄을 비워 두는 `Text`를 겹쳐 정한다(긴 글이 줄바꿈된 만큼 빈 줄이 더 붙지 않게).
    private var input: some View {
      ZStack(alignment: .topLeading) {
        Text(" ")
          .lineLimit(minLines, reservesSpace: true)
          .frame(maxWidth: .infinity, alignment: .topLeading)
        Text(MemoSizing.text(for: text))
          .lineLimit(maxLines.map { Swift.max(minLines, $0) })
          // `TextEditor`의 글은 세로 스크롤바 자리를 뺀 폭에서 줄바꿈되므로, 높이를 재는 글도 그만큼 좁게 둔다.
          .padding(.trailing, MemoSizing.scrollerWidth)
          .frame(maxWidth: .infinity, alignment: .topLeading)
      }
      .font(DesignTokens.Typography.body)
      .hidden()
      .overlay { editor }
      .overlay(alignment: .topLeading) {
        if text.isEmpty {
          Text(placeholder)
            .font(DesignTokens.Typography.body)
            .foregroundStyle(DesignTokens.Palette.textMuted)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      }
    }

    /// `TextEditor`의 기본 안쪽 여백만큼 키워 앉히고(바깥 여백을 음수로), 글이 `TextField`와 같은 자리에서 시작하게 한다.
    private var editor: some View {
      TextEditor(text: $text)
        .scrollContentBackground(.hidden)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .tint(DesignTokens.Palette.brandBright)
        .focused(focus ?? $ownFocus)
        .background { MemoWindowAnchorView(anchor: anchor) }
        .onKeyPress(keys: [.tab, Self.backTab]) { moveFocus(for: $0) }
        .accessibilityLabel(placeholder)
        .padding(.horizontal, -MemoSizing.editorInset.width)
        .padding(.vertical, -MemoSizing.editorInset.height)
    }

    /// Tab은 탭 문자를 넣지 않고 다음 칸으로, Shift+Tab은 앞 칸으로 포커스를 옮긴다(`TextEditor`는 Tab을 탭 문자로 받아 키보드만으로는 빠져나올 수 없다).
    /// 이 칸은 주변 칸을 모르므로 `@FocusState`가 아니라 AppKit의 키 뷰 순환(창의 `selectNextKeyView`)을 쓴다. 다른 `TextField`가 Tab으로 넘어가는 길과 같다.
    /// ⌃·⌥·⌘이 붙은 Tab은 건드리지 않고 AppKit에 맡긴다(⌃Tab은 `NSTextView`가 원래 다음 칸으로 보낸다). caps lock 같은 잠금 키는 상관없다.
    private func moveFocus(for press: KeyPress) -> KeyPress.Result {
      guard press.modifiers.isDisjoint(with: [.control, .option, .command]),
        let window = anchor.view?.window
      else { return .ignored }
      let backward = press.modifiers.contains(.shift) || press.key == Self.backTab
      let move = { backward ? window.selectPreviousKeyView(nil) : window.selectNextKeyView(nil) }
      if let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() {
        // 한글을 조합하는 중이면 조합 글자를 확정한 뒤에 옮긴다. 확정 안 된 채 포커스가 떠나면 `text`에 안 들어간 글자가 남는다.
        // 키 처리기 안에서 바로 확정하면(`unmarkText`든 `insertText`든) 조합 글자가 지워지는 것을 시험으로 봤다. 키 처리가 끝난 뒤로 미루면 남는다.
        // 칸에서 글을 확정한 뒤(`unmarkText`) 입력기의 조합 상태를 비운다(`discardMarkedText`).
        DispatchQueue.main.async {
          // 그 사이 포커스가 다른 곳으로 갔으면(클릭 등) 아무것도 하지 않는다.
          guard window.firstResponder === editor else { return }
          editor.unmarkText()
          editor.inputContext?.discardMarkedText()
          move()
        }
      } else {
        move()
      }
      return .handled
    }
  #else
    private var input: some View {
      TextField(placeholder, text: $text, prompt: prompt(placeholder), axis: .vertical)
        .textFieldStyle(.plain)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .tint(DesignTokens.Palette.brandBright)
        .modifier(MemoLineLimit(min: minLines, max: maxLines))
        .focused(focus ?? $ownFocus)
    }
  #endif
}

#if os(macOS)
  /// 맥 메모 칸(`TextEditor`)의 크기 계산.
  enum MemoSizing {
    /// `TextEditor` 안의 글이 칸 가장자리에서 떨어지는 기본 간격(가로: 줄 앞뒤 여백, 세로: 위아래 여백).
    static let editorInset = CGSize(width: 5, height: 0)

    /// 세로 스크롤바가 글 폭에서 가져가는 폭. 늘 보이는 막대(`.legacy`)일 때만 자리를 차지하고, 겹쳐 뜨는 막대(`.overlay`)는 0이다.
    static var scrollerWidth: CGFloat {
      NSScroller.preferredScrollerStyle == .legacy
        ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    }

    /// 높이를 재려고 숨긴 `Text`에 넣는 글. 줄바꿈으로 끝나는 글(막 return을 친 글)은 `Text`가 마지막 빈 줄을 세지 않으므로 끝에 보이지 않는 글자를 하나 둔다.
    static func text(for text: String) -> String {
      text.hasSuffix("\n") ? text + "\u{200B}" : text
    }
  }
#endif

#if os(macOS)
  /// `MemoField`가 든 창을 알려 주는 참조. `onKeyPress`는 어느 창에서 불렸는지 알려 주지 않아서, 칸 뒤에 보이지 않는 `NSView`를 깔아 둔다.
  /// (`NSApp.keyWindow`는 키 창이 아닌 창에서는 이 칸의 창이 아니므로 쓰지 않는다. 시험 창이 그렇다.)
  private final class MemoWindowAnchor {
    weak var view: NSView?
  }

  private struct MemoWindowAnchorView: NSViewRepresentable {
    let anchor: MemoWindowAnchor

    func makeNSView(context: Context) -> NSView {
      let view = NSView()
      view.setAccessibilityElement(false)
      anchor.view = view
      return view
    }

    func updateNSView(_ nsView: NSView, context: Context) { anchor.view = nsView }
  }
#endif

/// 메모 칸의 줄 수 한도: `max`가 없으면 `min`줄부터 끝없이, 있으면 `min...max`줄(그 뒤로는 안에서 스크롤).
private struct MemoLineLimit: ViewModifier {
  let min: Int
  let max: Int?

  @ViewBuilder
  func body(content: Content) -> some View {
    if let max {
      content.lineLimit(min...Swift.max(min, max))
    } else {
      content.lineLimit(min...)
    }
  }
}

/// 자리 표시 글자는 textMuted로 칠한다.
private func prompt(_ placeholder: String) -> Text {
  Text(placeholder).foregroundStyle(DesignTokens.Palette.textMuted)
}
