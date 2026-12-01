#if os(macOS)
  import AppKit
  import SwiftUI

  /// 보드의 날짜 이동 키(`BoardShortcut`)를 받는 로컬 키 모니터. 키 창으로 가는 `keyDown`을 메뉴·키 동치보다 먼저 보고,
  /// 보드가 처리할 때만 삼킨다(처리하지 않으면 이벤트를 그대로 돌려줘 글 칸 등이 평소대로 받는다).
  /// 숨은 버튼의 `keyboardShortcut`은 글 칸의 ⌘←/→(줄 처음/끝 이동)까지 가로채서 쓰지 않는다.
  @MainActor
  final class BoardKeyMonitor {
    /// 보드 화면이 보이는지(관리 화면이면 false).
    var isBoard = true
    /// SwiftUI가 아는 시트(빠른 메모)가 떠 있는지. 창 쪽 시트(`attachedSheet`)는 이벤트에서 따로 읽는다.
    var sheetShown = false
    var onAction: (BoardShortcut) -> Void = { _ in }

    /// `deinit`에서도 떼려고 격리 밖에 둔다. 읽고 쓰는 곳은 메인 스레드뿐이다.
    private nonisolated(unsafe) var token: Any?

    /// 이미 달려 있으면 다시 달지 않는다.
    func start() {
      guard token == nil else { return }
      token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        // 로컬 모니터는 메인 스레드에서 불린다. 이벤트는 여기서 돌려주고, 삼킬지만 격리 안에서 정한다.
        let handled = MainActor.assumeIsolated { self?.handle(event) ?? false }
        return handled ? nil : event
      }
    }

    func stop() {
      guard let token else { return }
      NSEvent.removeMonitor(token)
      self.token = nil
    }

    deinit {
      if let token { NSEvent.removeMonitor(token) }
    }

    /// 이 키를 보드가 처리했으면 true.
    private func handle(_ event: NSEvent) -> Bool {
      // 키 창으로 온 키만 본다. 시트 창(위에 뜬 시트, 알림)은 보드가 아니다.
      guard let window = event.window, window === NSApp.keyWindow else { return false }
      let windowHasSheet = window.sheetParent != nil || window.attachedSheet != nil
      guard
        let action = BoardShortcut.action(
          keyCode: event.keyCode, modifiers: Self.modifiers(of: event), isBoard: isBoard,
          // 글을 적는 중이면 첫 응답자가 필드 에디터(`NSTextView`)나 글 편집기다.
          isEditingText: window.firstResponder is NSText, sheetShown: sheetShown || windowHasSheet)
      else { return false }
      onAction(action)
      return true
    }

    /// 화살표 키가 함께 싣는 `numericPad`, `function` 등은 버리고 네 수식키만 남긴다.
    private static func modifiers(of event: NSEvent) -> BoardShortcut.Modifiers {
      let flags = event.modifierFlags
      var result: BoardShortcut.Modifiers = []
      if flags.contains(.command) { result.insert(.command) }
      if flags.contains(.option) { result.insert(.option) }
      if flags.contains(.shift) { result.insert(.shift) }
      if flags.contains(.control) { result.insert(.control) }
      return result
    }
  }

  extension View {
    /// 보기가 나타나 있는 동안 날짜 이동 키를 받는다. `onAction`은 보드 상태(`@State`)가 아니라 참조 타입만 건드려야 한다
    /// (나타날 때의 클로저를 계속 쓴다).
    func boardKeys(isBoard: Bool, sheetShown: Bool, onAction: @escaping (BoardShortcut) -> Void) -> some View {
      modifier(BoardKeysModifier(isBoard: isBoard, sheetShown: sheetShown, onAction: onAction))
    }
  }

  private struct BoardKeysModifier: ViewModifier {
    let isBoard: Bool
    let sheetShown: Bool
    let onAction: (BoardShortcut) -> Void

    @State private var monitor = BoardKeyMonitor()

    func body(content: Content) -> some View {
      content
        .onAppear {
          monitor.onAction = onAction
          monitor.start()
        }
        .onDisappear { monitor.stop() }
        .onChange(of: isBoard, initial: true) { _, next in monitor.isBoard = next }
        .onChange(of: sheetShown, initial: true) { _, next in monitor.sheetShown = next }
    }
  }
#endif
