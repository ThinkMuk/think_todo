#if os(macOS)
  import AppKit
  import Observation
  import SwiftUI
  import Testing

  @testable import ThinkTodo

  /// 맥 메모 칸에서 return이 줄바꿈인지(입력이 끝나는 제출이 아닌지).
  /// 세로로 늘어나는 `TextField`는 맥에서 return을 제출로 받아 시트의 기본 단추("완료")가 눌려 닫혔다. 예전 칸으로 되돌리면 첫 시험이 빨개진다.
  ///
  /// 한계: 시험 창은 키 창이 될 수 없어(앱이 활성이 아니다) 앱의 실제 키 이벤트 길(`NSApp.sendEvent`)을 쓰지 못한다.
  /// 그래서 포커스 칸에 return을 직접 해석시킬 뿐, "기본 단추가 실제로 안 눌린다"는 것은 이 시험으로 확인하지 못한다(화면에서 확인해야 한다).
  @MainActor
  @Suite(.serialized) struct MemoFieldReturnTests {
    /// 입력 글과 단추가 불린 횟수. 뷰 바깥에서 읽으려고 따로 둔다.
    @Observable
    final class Box {
      var memo = ""
      /// 기본 단추("완료")가 불린 횟수.
      var done = 0
      /// ⌘return 단추가 불린 횟수.
      var saved = 0
    }

    /// 할 일 상세 시트와 같은 단추 짜임: 메모 칸, "완료"(기본 단추), 숨은 ⌘return 단추.
    struct Harness: View {
      @Bindable var box: Box
      @FocusState private var memoFocused: Bool

      var body: some View {
        VStack(alignment: .leading, spacing: 16) {
          MemoField(text: $box.memo, minLines: 4, maxLines: 10, focus: $memoFocused)
          Button("완료") { box.done += 1 }
            .keyboardShortcut(.defaultAction)
        }
        .padding(20)
        .frame(width: 480)
        .background {
          Button("저장") { box.saved += 1 }
            .keyboardShortcut(.return, modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
        }
        .task {
          try? await Task.sleep(for: .milliseconds(150))
          memoFocused = true
        }
      }
    }

    struct Hosted {
      let window: NSWindow
      let box: Box

      /// 지금 포커스가 있는 편집기(`NSTextView`).
      var editor: NSTextView? { window.firstResponder as? NSTextView }

      func close() { window.contentView = nil }
    }

    /// 메모 칸에 포커스를 둔 채 창에 올린다.
    static func open() async -> Hosted {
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
        if window.firstResponder is NSTextView { break }
      }
      return Hosted(window: window, box: box)
    }

    static func keyDown(_ keyCode: UInt16, _ characters: String, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) -> NSEvent? {
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)
    }

    /// 수식 키 없는 return을 포커스 칸이 해석하게 한다(실제 앱에서도 포커스 칸이 먼저 받는다).
    static func pressReturn(in hosted: Hosted) async {
      if let event = keyDown(36, "\r", in: hosted.window) { hosted.editor?.interpretKeyEvents([event]) }
      try? await Task.sleep(for: .milliseconds(200))
    }

    /// ⌘return. 수식 키가 있는 키는 창이 키 등가물(숨은 저장 단추)을 먼저 찾으므로 그 길 그대로 보낸다.
    static func pressCommandReturn(in window: NSWindow) async {
      if let event = keyDown(36, "\r", modifiers: .command, in: window) { _ = window.performKeyEquivalent(with: event) }
      try? await Task.sleep(for: .milliseconds(200))
    }

    /// return은 글을 끝내지 않고 줄바꿈을 넣는다(앞뒤 글이 그대로 이어진다).
    @Test func returnInTheMemoFieldInsertsALineBreak() async throws {
      let hosted = await Self.open()
      defer { hosted.close() }
      let editor = try #require(hosted.editor)
      editor.insertText("첫째", replacementRange: editor.selectedRange())
      await Self.pressReturn(in: hosted)
      editor.insertText("둘째", replacementRange: editor.selectedRange())
      try? await Task.sleep(for: .milliseconds(200))
      #expect(hosted.box.memo == "첫째\n둘째")
    }

    /// ⌘return은 메모 안에서도 저장 단추를 누르고 줄바꿈을 넣지 않는다.
    @Test func commandReturnStillReachesTheSaveButtonFromTheMemoField() async throws {
      let hosted = await Self.open()
      defer { hosted.close() }
      let editor = try #require(hosted.editor)
      editor.insertText("글", replacementRange: editor.selectedRange())
      await Self.pressCommandReturn(in: hosted.window)
      #expect(hosted.box.saved == 1)
      #expect(hosted.box.done == 0)
      #expect(hosted.box.memo == "글")
    }
  }
#endif
