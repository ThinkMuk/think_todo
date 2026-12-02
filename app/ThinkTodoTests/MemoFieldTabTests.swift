#if os(macOS)
  import AppKit
  import Observation
  import SwiftUI
  import Testing

  @testable import ThinkTodo

  /// 맥 메모 칸에서 Tab이 글에 탭 문자를 넣지 않고 다음 칸(Shift+Tab은 앞 칸)으로 포커스를 옮기는지.
  /// `TextEditor`(`NSTextView`)는 Tab을 탭 문자로 받아서, 키보드만으로는 메모 칸에서 빠져나올 수 없었다.
  ///
  /// 키는 `NSWindow.sendEvent(_:)`로 보낸다. 앱의 `NSApp.sendEvent`가 키 창에 넘기는 바로 그 다음 길이다.
  /// 이 길에서 키는 창 안의 `NSHostingView.keyDown`이 먼저 받아 SwiftUI의 `onKeyPress` 처리기에 넘기고, 처리기가 안 받으면 포커스 칸(`NSTextView`)이 받는다.
  /// 한계: 시험 창은 키 창이 될 수 없어(앱이 활성이 아니다) `NSApp.sendEvent` 자체와, 앱 메뉴 단축키·입력기(IME)가 끼는 길은 타지 않는다.
  /// 그래서 한글 조합 중 Tab은 `setMarkedText`로 조합 상태만 흉내 낼 뿐 실제 입력기(한글 2벌식 등)의 처리를 재현하지 못한다(화면에서 확인해야 한다).
  /// `done == 0`도 기본 단추가 안 눌린다는 확인이 아니다(`sendEvent`는 키 등가물을 찾지 않는다).
  @MainActor
  @Suite(.serialized) struct MemoFieldTabTests {
    /// 세 칸의 글. 뷰 바깥에서 읽으려고 따로 둔다.
    @Observable
    final class Box {
      var before = ""
      var memo = ""
      var after = ""
      var done = 0
      /// 메모 칸에 넘긴 `focus:` 바인딩의 값.
      var memoFocused = false
    }

    /// 앞 칸, 메모 칸, 뒤 칸. 할 일 상세 시트처럼 메모 칸이 다른 입력칸 사이에 낀 짜임.
    struct Harness: View {
      @Bindable var box: Box
      @FocusState private var memoFocused: Bool

      var body: some View {
        VStack(alignment: .leading, spacing: 16) {
          TextField("앞", text: $box.before)
          MemoField(text: $box.memo, minLines: 4, maxLines: 10, focus: $memoFocused)
          TextField("뒤", text: $box.after)
          Button("완료") { box.done += 1 }
            .keyboardShortcut(.defaultAction)
        }
        .padding(20)
        .frame(width: 480)
        .onChange(of: memoFocused) { _, focused in box.memoFocused = focused }
        .task {
          try? await Task.sleep(for: .milliseconds(150))
          memoFocused = true
        }
      }
    }

    struct Hosted {
      let window: NSWindow
      let box: Box
      /// 처음 포커스를 받은 메모 칸의 편집기.
      let memoEditor: NSTextView

      /// 지금 포커스가 있는 편집기(`NSTextView`). 한 줄 칸이면 칸들이 같이 쓰는 필드 에디터다.
      var editor: NSTextView? { window.firstResponder as? NSTextView }

      /// 포커스가 아직 메모 칸의 편집기에 있는가.
      var focusIsInMemo: Bool { window.firstResponder === memoEditor }

      func close() { window.contentView = nil }
    }

    /// 메모 칸에 포커스를 둔 채 창에 올린다.
    static func open() async throws -> Hosted {
      let box = Box()
      let hosting = NSHostingView(rootView: Harness(box: box))
      hosting.frame = NSRect(x: 0, y: 0, width: 480, height: 420)
      let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = hosting
      window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
      window.makeKeyAndOrderFront(nil)
      for _ in 0..<20 {
        try? await Task.sleep(for: .milliseconds(100))
        hosting.layoutSubtreeIfNeeded()
        if let editor = window.firstResponder as? NSTextView, !editor.isFieldEditor { break }
      }
      let memoEditor = try #require(window.firstResponder as? NSTextView)
      try #require(!memoEditor.isFieldEditor)
      return Hosted(window: window, box: box, memoEditor: memoEditor)
    }

    static func keyDown(
      _ keyCode: UInt16, _ characters: String, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow
    ) -> NSEvent? {
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)
    }

    /// Tab(48). 앱이 키 창에 넘기는 길과 같게 창의 `sendEvent`로 보낸다. 포커스 이동까지는 동기로 끝난다.
    /// `characters`를 안 주면 실제 키보드처럼 Shift+Tab은 되돌림 탭(U+0019), 나머지는 탭 문자로 보낸다.
    static func pressTab(in window: NSWindow, modifiers: NSEvent.ModifierFlags = [], characters: String? = nil) {
      let characters = characters ?? (modifiers.contains(.shift) ? "\u{19}" : "\t")
      if let event = keyDown(48, characters, modifiers: modifiers, in: window) { window.sendEvent(event) }
    }

    /// 바인딩·`@FocusState`가 뷰에 퍼지길 기다린다.
    static func settle() async { try? await Task.sleep(for: .milliseconds(200)) }

    /// 지금 포커스가 있는 칸에 글을 넣는다.
    static func type(_ text: String, into hosted: Hosted) async {
      hosted.editor?.insertText(text, replacementRange: hosted.editor?.selectedRange() ?? NSRange(location: 0, length: 0))
      await settle()
    }

    /// Tab은 글에 탭 문자를 넣지 않고, 포커스를 메모 칸 밖 뒤 칸으로 옮긴다. `focus:` 바인딩도 따라 꺼진다.
    @Test func tabLeavesTheMemoFieldForTheNextFieldWithoutInsertingATab() async throws {
      let hosted = try await Self.open()
      defer { hosted.close() }
      await Self.type("글", into: hosted)
      #expect(hosted.box.memoFocused)
      Self.pressTab(in: hosted.window)
      #expect(!hosted.focusIsInMemo)
      await Self.type("뒤", into: hosted)
      #expect(hosted.box.after == "뒤")
      #expect(hosted.box.before == "")
      #expect(hosted.box.memo == "글")
      #expect(!hosted.box.memoFocused)
    }

    /// Shift+Tab은 앞 칸으로 가고 역시 탭 문자를 넣지 않는다.
    @Test func shiftTabLeavesTheMemoFieldForThePreviousField() async throws {
      let hosted = try await Self.open()
      defer { hosted.close() }
      await Self.type("글", into: hosted)
      Self.pressTab(in: hosted.window, modifiers: .shift)
      #expect(!hosted.focusIsInMemo)
      await Self.type("앞", into: hosted)
      #expect(hosted.box.before == "앞")
      #expect(hosted.box.after == "")
      #expect(hosted.box.memo == "글")
      #expect(!hosted.box.memoFocused)
    }

    /// Shift+Tab이 글자를 탭 문자로 실어 와도(`characters`가 `\t`) 앞 칸으로 간다.
    @Test func shiftTabWithATabCharacterStillGoesToThePreviousField() async throws {
      let hosted = try await Self.open()
      defer { hosted.close() }
      await Self.type("글", into: hosted)
      Self.pressTab(in: hosted.window, modifiers: .shift, characters: "\t")
      #expect(!hosted.focusIsInMemo)
      await Self.type("앞", into: hosted)
      #expect(hosted.box.before == "앞")
      #expect(hosted.box.memo == "글")
    }

    /// caps lock이 켜져 있어도 Tab은 다음 칸으로 간다(잠금 키는 수식 키로 치지 않는다).
    @Test func capsLockDoesNotStopTabFromMovingFocus() async throws {
      let hosted = try await Self.open()
      defer { hosted.close() }
      await Self.type("글", into: hosted)
      Self.pressTab(in: hosted.window, modifiers: .capsLock)
      #expect(!hosted.focusIsInMemo)
      await Self.type("뒤", into: hosted)
      #expect(hosted.box.after == "뒤")
      #expect(hosted.box.memo == "글")
    }

    /// ⌥Tab처럼 수식 키가 붙은 Tab은 가로채지 않고 편집기에 맡긴다(포커스가 메모 칸에 남는다). 가로채는 건 수식 키 없는 Tab과 Shift+Tab뿐이다.
    /// ⌃Tab은 여기서 가를 수 없다: `NSTextView`가 원래 ⌃Tab을 "다음 칸으로"로 받아, 우리가 가로채든 말든 포커스가 나간다.
    @Test func optionTabIsLeftToTheEditor() async throws {
      let hosted = try await Self.open()
      defer { hosted.close() }
      await Self.type("글", into: hosted)
      Self.pressTab(in: hosted.window, modifiers: .option)
      #expect(hosted.focusIsInMemo)
      await Self.settle()
      #expect(hosted.box.after == "")
      #expect(hosted.box.before == "")
    }

    /// return은 여전히 줄바꿈이고, 줄바꿈 뒤에 Tab을 눌러도 글이 그대로다.
    @Test func returnStillInsertsALineBreakAndTabDoesNotDisturbIt() async throws {
      let hosted = try await Self.open()
      defer { hosted.close() }
      await Self.type("첫째", into: hosted)
      if let event = Self.keyDown(36, "\r", in: hosted.window) { hosted.window.sendEvent(event) }
      await Self.settle()
      await Self.type("둘째", into: hosted)
      #expect(hosted.box.memo == "첫째\n둘째")
      Self.pressTab(in: hosted.window)
      await Self.settle()
      #expect(hosted.box.memo == "첫째\n둘째")
      #expect(hosted.box.done == 0)
    }

    /// 한글 조합 중(조합 글자가 밑줄로 떠 있는 `marked text` 상태)에 Tab을 눌러도 조합 글자가 사라지거나 두 번 들어가지 않고, 탭 문자도 안 들어간다.
    /// 한계: `setMarkedText`로 조합 상태만 흉내 낸다. 실제 입력기가 Tab을 받아 확정하는 길은 시험 창에서 탈 수 없어 이 시험이 확인하지 못한다.
    @Test func tabWhileComposingKeepsTheComposedTextExactlyOnce() async throws {
      let hosted = try await Self.open()
      defer { hosted.close() }
      await Self.type("가", into: hosted)
      hosted.memoEditor.setMarkedText(
        "ㅎ", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
      #expect(hosted.memoEditor.hasMarkedText())
      Self.pressTab(in: hosted.window)
      // 조합 글자는 키 처리가 끝난 뒤에 확정하고 옮기므로, 한 박자 기다린다.
      await Self.settle()
      #expect(!hosted.focusIsInMemo)
      #expect(!hosted.memoEditor.hasMarkedText())
      #expect(hosted.box.memo == "가ㅎ")
      #expect(hosted.memoEditor.string == "가ㅎ")
      await Self.type("뒤", into: hosted)
      #expect(hosted.box.after == "뒤")
      #expect(hosted.box.memo == "가ㅎ")
    }
  }
#endif
