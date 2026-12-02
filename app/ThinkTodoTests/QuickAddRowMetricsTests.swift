#if os(macOS)
  import SwiftUI
  import Testing

  @testable import ThinkTodo

  /// 맥 할 일 추가 줄의 여백과 크기(설계 1.2). iOS 값은 그대로라 여기서 확인하지 않는다.
  @Suite struct QuickAddRowMetricsTests {
    @Test func chipSpacing() {
      #expect(CategoryChip.dotSize == 10)
      #expect(CategoryChip.trailingPadding == 12)
    }

    @Test func capsuleSpacing() {
      #expect(QuickAddField<EmptyView>.leadingInset == 8)
      #expect(QuickAddField<EmptyView>.dividerHeight == 22)
      #expect(QuickAddField<EmptyView>.inputLeadingAfterChip == 14)
      #expect(QuickAddField<EmptyView>.height == 44)
    }

    @Test func addRowOuterPadding() {
      #expect(PickedDayColumn.inputInsets == EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
    }
  }
#endif
