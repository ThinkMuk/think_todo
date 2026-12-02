#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing

  @testable import ThinkTodo

  /// 맥 메모 칸(`TextEditor`)의 크기: 줄 수에 따라 자라고, 안쪽 여백이 `TextField`일 때와 같다.
  @MainActor
  @Suite(.serialized) struct MemoFieldSizingTests {
    struct Host: View {
      @State var text: String
      let minLines: Int
      let maxLines: Int?
      var body: some View {
        MemoField(text: $text, minLines: minLines, maxLines: maxLines)
          .frame(width: 440)
      }
    }

    struct Measured {
      /// 칸 전체의 높이(안쪽 여백 위아래 16씩 포함).
      let height: CGFloat
      /// `TextEditor`를 감싼 스크롤 뷰의 높이(칸이 글에 내준 높이).
      let scrollHeight: CGFloat
      /// 편집기가 실제로 펴 놓은 글의 높이.
      let usedHeight: CGFloat
      let inset: CGSize
      let linePadding: CGFloat
    }

    static func textView(in view: NSView) -> NSTextView? {
      if let found = view as? NSTextView { return found }
      for child in view.subviews { if let found = textView(in: child) { return found } }
      return nil
    }

    static func measure(_ text: String, minLines: Int, maxLines: Int?) async throws -> Measured {
      let hosting = NSHostingView(rootView: Host(text: text, minLines: minLines, maxLines: maxLines))
      hosting.frame = NSRect(x: 0, y: 0, width: 440, height: 600)
      let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = hosting
      defer { window.contentView = nil }
      for _ in 0..<5 {
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(60))
      }
      hosting.layoutSubtreeIfNeeded()
      let tv = try #require(textView(in: hosting))
      let scroll = try #require(tv.enclosingScrollView)
      let layout = try #require(tv.layoutManager)
      let container = try #require(tv.textContainer)
      return Measured(
        height: hosting.fittingSize.height, scrollHeight: scroll.frame.height,
        usedHeight: layout.usedRect(for: container).height, inset: tv.textContainerInset,
        linePadding: container.lineFragmentPadding)
    }

    static func lines(_ count: Int) -> String { (1...count).map { "줄 \($0)" }.joined(separator: "\n") }

    // MARK: 숨긴 Text에 넣는 글

    @Test func sizingTextAddsAnInvisibleCharacterOnlyAfterATrailingLineBreak() {
      #expect(MemoSizing.text(for: "") == "")
      #expect(MemoSizing.text(for: "가나") == "가나")
      #expect(MemoSizing.text(for: "가\n나") == "가\n나")
      #expect(MemoSizing.text(for: "가\n") == "가\n\u{200B}")
      #expect(MemoSizing.text(for: "가\n\n") == "가\n\n\u{200B}")
    }

    // MARK: 높이

    /// 한 줄 높이: 11줄과 12줄(늘 안 막힌 칸)의 차이.
    static func lineHeight() async throws -> CGFloat {
      let eleven = try await measure(lines(11), minLines: 3, maxLines: nil).height
      let twelve = try await measure(lines(12), minLines: 3, maxLines: nil).height
      return twelve - eleven
    }

    @Test func emptyAndShortTextFillTheMinimumLines() async throws {
      let unit = try await Self.lineHeight()
      #expect(unit > 10)
      let empty = try await Self.measure("", minLines: 4, maxLines: 10).height
      let one = try await Self.measure("한 줄", minLines: 4, maxLines: 10).height
      let four = try await Self.measure(Self.lines(4), minLines: 4, maxLines: 10).height
      let five = try await Self.measure(Self.lines(5), minLines: 4, maxLines: 10).height
      #expect(empty == one)
      #expect(one == four)
      #expect(abs(five - four - unit) < 0.5)
    }

    @Test func theBoxStopsGrowingAtTheMaximumLines() async throws {
      let ten = try await Self.measure(Self.lines(10), minLines: 4, maxLines: 10).height
      let twelve = try await Self.measure(Self.lines(12), minLines: 4, maxLines: 10).height
      #expect(ten == twelve)
      // 상한이 없으면 계속 자란다.
      let unbounded = try await Self.measure(Self.lines(12), minLines: 4, maxLines: nil).height
      #expect(unbounded > twelve)
    }

    @Test func aTrailingLineBreakAddsALine() async throws {
      let unit = try await Self.lineHeight()
      let withoutBreak = try await Self.measure(Self.lines(5), minLines: 3, maxLines: nil).height
      let withBreak = try await Self.measure(Self.lines(5) + "\n", minLines: 3, maxLines: nil).height
      #expect(abs(withBreak - withoutBreak - unit) < 0.5)
    }

    /// 줄바꿈 없이 길어서 접힌 글: 칸이 글을 다 담고(안에서 스크롤하지 않고), 빈 줄을 두 줄 넘게 남기지도 않는다.
    @Test(arguments: [
      String(repeating: "The quick brown fox jumps over the lazy dog. ", count: 12),
      String(repeating: "오늘은 날씨가 좋아서 산책을 다녀왔고 저녁에는 친구와 만나 이야기했다 ", count: 8),
      String(repeating: "아주 긴 한 줄 메모입니다 ", count: 30),
      "첫째 줄입니다\n" + String(repeating: "둘째 줄은 조금 깁니다 ", count: 14) + "\n셋째",
    ])
    func wrappedLongTextFitsWithoutAnInnerScrollAndWithoutBlankLines(text: String) async throws {
      let unit = try await Self.lineHeight()
      let measured = try await Self.measure(text, minLines: 3, maxLines: nil)
      #expect(measured.scrollHeight >= measured.usedHeight - 1)
      #expect(measured.scrollHeight < measured.usedHeight + 2 * unit)
    }

    // MARK: 글 자리

    /// 칸이 `TextEditor`의 안쪽 여백을 이만큼으로 보고 상쇄한다. 실제 편집기의 값과 같아야 글이 `TextField`와 같은 자리에서 시작한다.
    @Test func theInsetCorrectionMatchesTheRealEditor() async throws {
      let measured = try await Self.measure("가", minLines: 3, maxLines: nil)
      #expect(measured.inset.width + measured.linePadding == MemoSizing.editorInset.width)
      #expect(measured.inset.height == MemoSizing.editorInset.height)
    }
  }
#endif
