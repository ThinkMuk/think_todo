import Foundation

/// 빠른 메모를 하나 추가한 뒤 닫을지.
enum QuickMemoCloseRule: Equatable {
  /// 추가해도 닫지 않는다. 입력을 비우고 고른 카테고리와 포커스를 유지해 이어서 적는다. "완료"로 닫는다.
  case staysOpen
  /// 하나 추가하면 닫는다(위젯·딥링크로 열었을 때).
  case closesAfterAdd
}

/// 빠른 메모를 연 곳.
enum QuickMemoOpener: Equatable {
  /// 오늘 화면 머리의 `+`.
  case addButton
  /// 위젯·잠금화면·`thinktodo://add`.
  case deepLink
}

/// 빠른 메모의 닫힘 규칙을 정하는 순수 판단. 시트·팝오버와 두 루트가 같은 판단을 쓴다(맥 테스트가 컴파일한다).
enum QuickMemoPresentation {
  /// 여는 곳에 따른 닫힘 규칙. `current`는 지금 열려 있으면 그 규칙, 닫혀 있으면 nil이다. `alwaysStaysOpen`은 맥이면 true.
  /// 이미 열려 있으면 연 방식이 달라도 규칙을 바꾸지 않는다(`+`로 연 채 딥링크가 와도 이어 적기가 유지된다).
  static func rule(opener: QuickMemoOpener, current: QuickMemoCloseRule?, alwaysStaysOpen: Bool) -> QuickMemoCloseRule {
    if alwaysStaysOpen { return .staysOpen }
    if let current { return current }
    switch opener {
    case .addButton: return .staysOpen
    case .deepLink: return .closesAfterAdd
    }
  }

  /// 추가(return·보내기)를 마친 뒤 닫을지. 이어 적기는 닫지 않는다.
  /// 한 번에 닫기는 저장에 성공했고 입력에 남은 글이 없을 때만 닫는다(저장하는 동안 더 적은 글이나 실패한 글은 열어 둔 채 남긴다).
  static func closesAfterSubmit(rule: QuickMemoCloseRule, saved: Bool, isBlankAfterSave: Bool) -> Bool {
    switch rule {
    case .staysOpen: false
    case .closesAfterAdd: saved && isBlankAfterSave
    }
  }
}
