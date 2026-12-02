import SwiftUI
import WidgetKit

// 크기별·스타일별 미리보기. 예시 항목(`TodayEntry.sample`)만 쓰므로 저장소를 열지 않는다.
// 시스템 모드(색을 걷어 내는 렌더링)는 미리보기에서 강제할 수 없어 여기에 없다.

#Preview("소형 · 기본", as: .systemSmall) {
  TodayWidget()
} timeline: {
  TodayEntry.sample(at: .now, style: .standard)
}

#Preview("소형 · 반투명풍", as: .systemSmall) {
  TodayWidget()
} timeline: {
  TodayEntry.sample(at: .now, style: .translucent)
}

#Preview("중형 · 기본", as: .systemMedium) {
  TodayWidget()
} timeline: {
  TodayEntry.sample(at: .now, style: .standard)
}

#Preview("중형 · 반투명풍", as: .systemMedium) {
  TodayWidget()
} timeline: {
  TodayEntry.sample(at: .now, style: .translucent)
}

#Preview("대형 · 기본", as: .systemLarge) {
  TodayWidget()
} timeline: {
  TodayEntry.sample(at: .now, style: .standard)
}

#Preview("대형 · 반투명풍", as: .systemLarge) {
  TodayWidget()
} timeline: {
  TodayEntry.sample(at: .now, style: .translucent)
}
