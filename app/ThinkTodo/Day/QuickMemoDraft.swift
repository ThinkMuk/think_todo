import Foundation

/// 빠른 메모 시트(`QuickMemoSheet`)가 적던 글을 어떻게 다룰지 정하는 순수 판단.
/// 시트는 iOS에만 있어 맥 테스트가 컴파일하지 못하므로, 판단만 이 파일로 빼 두었다.
enum QuickMemoDraft {
  /// 공백과 줄바꿈뿐이거나 비어 있으면 true. 저장할 것이 없다.
  static func isBlank(_ text: String) -> Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  /// 아래로 끌어 닫는 것을 막을지. 적던 글이 있거나 저장하는 중이면 막아 "완료"로만 닫게 한다(저장에 실패해도 글을 잃지 않는다).
  static func blocksInteractiveDismiss(text: String, isSaving: Bool) -> Bool {
    !isBlank(text) || isSaving
  }

  /// 시트가 사라질 때 안전장치로 저장할지. 적던 글이 있고, 그 글을 이미 저장하는 중이 아닐 때만(같은 글을 두 번 넣지 않는다).
  static func shouldSaveOnDisappear(text: String, isSaving: Bool) -> Bool {
    !isBlank(text) && !isSaving
  }

  /// 저장에 성공한 뒤 입력창에 남길 글. `saved`는 저장을 시작할 때의 글, `current`는 저장이 끝난 지금의 글이다.
  /// 저장하는 동안 글이 바뀌었으면 그 글을 지우지 않는다. 앞뒤 공백만 달라진 것은 같은 글로 본다(저장 쪽도 앞뒤 공백을 뺀다).
  static func textAfterSuccessfulSave(saved: String, current: String) -> String {
    let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
    return trim(current) == trim(saved) ? "" : current
  }
}
