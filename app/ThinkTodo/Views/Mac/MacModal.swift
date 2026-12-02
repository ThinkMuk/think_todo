#if os(macOS)
  import AppKit
  import SwiftUI

  /// 설정 안에서 포커스를 받을 자리. "설정 열기"가 채용 칸의 사람인 키 칸으로 곧장 보낸다.
  enum SettingsSection: Hashable {
    case jobs
  }

  /// 위 막대의 아이콘이 여는 관리 모달. 창 위에 시트 하나로 뜨고, 닫는 길은 오른쪽 위 ×와 esc뿐이다.
  /// 시트의 같음은 종류만 본다: 포커스 요청만 다른 설정은 같은 시트다(`id`).
  enum MacModal: Identifiable, Hashable {
    case categories
    case routines
    case settings(focus: SettingsSection?)

    /// 시트 높이(셋 다 같다).
    static let height: CGFloat = 520
    /// 머리 줄 높이.
    static let headerHeight: CGFloat = 48
    /// 머리와 본문의 가로 패딩(`Space.lg`).
    static let sideInset: CGFloat = DesignTokens.Space.lg

    enum ID: Hashable {
      case categories, routines, settings
    }

    var id: ID {
      switch self {
      case .categories: .categories
      case .routines: .routines
      case .settings: .settings
      }
    }

    /// 시트 폭. 카테고리 480, 루틴 520, 설정 560.
    var width: CGFloat {
      switch self {
      case .categories: 480
      case .routines: 520
      case .settings: 560
      }
    }

    /// 본문 내용 폭(시트 폭에서 가로 패딩 20씩을 뺀 값). 설정은 520이다.
    var contentWidth: CGFloat { width - 2 * Self.sideInset }

    var title: String {
      switch self {
      case .categories: "카테고리"
      case .routines: "루틴"
      case .settings: "설정"
      }
    }

    /// 머리 오른쪽 추가 단추의 접근성 이름. 없으면(설정) 단추를 그리지 않는다.
    var addLabel: String? {
      switch self {
      case .categories: "카테고리 추가"
      case .routines: "루틴 추가"
      case .settings: nil
      }
    }

    /// 편집 화면 머리 왼쪽 "‹ 카테고리/루틴"의 글자. 편집 화면이 없는 설정은 nil이다.
    var backLabel: String? {
      switch self {
      case .categories: "카테고리"
      case .routines: "루틴"
      case .settings: nil
      }
    }

    /// 편집 화면 머리 가운데의 제목. 편집 화면이 없는 설정은 nil이다.
    func editTitle(isNew: Bool) -> String? {
      guard let backLabel else { return nil }
      return "\(backLabel) \(isNew ? "추가" : "편집")"
    }

    /// 위 막대 아이콘의 톤: 그 모달이 열려 있으면 `brand`. 종류로 견주므로 포커스 요청이 붙은 설정도 톱니를 밝힌다.
    static func iconTone(open: MacModal?, target: MacModal) -> IconButton.Tone {
      open?.id == target.id ? .brand : .neutral
    }
  }

  /// 시트가 하나만 뜨게 하는 순수 규칙. 빠른 메모, 할 일 상세, 관리 모달은 한꺼번에 뜨지 않는다.
  /// 하나가 떠 있으면 나머지를 여는 길(위 막대 아이콘, "새 할 일", 행 누르기)이 막힌다.
  enum MacSheetGate {
    /// 시트가 떠 있는지. 보드 키(`boardKeys`의 `sheetShown`)와 ⌘T가 이 값으로 꺼진다.
    static func sheetShown(quickMemo: Bool, detail: Bool, modal: MacModal?) -> Bool {
      quickMemo || detail || modal != nil
    }

    /// 시트가 없을 때만 보드 단축키(⌘T "오늘로")를 듣는다.
    static func allowsBoardShortcuts(quickMemo: Bool, detail: Bool, modal: MacModal?) -> Bool {
      !sheetShown(quickMemo: quickMemo, detail: detail, modal: modal)
    }

    /// 할 일 상세나 관리 모달이 떠 있으면 빠른 메모를 올리지 않는다.
    static func canOpenQuickMemo(detail: Bool, modal: MacModal?) -> Bool {
      !detail && modal == nil
    }

    /// 다른 시트(빠른 메모, 관리 모달)나 상세가 이미 떠 있으면 할 일 상세를 올리지 않는다(시트 위의 시트는 없다).
    static func canOpenDetail(quickMemo: Bool, detail: Bool, modal: MacModal?) -> Bool {
      !sheetShown(quickMemo: quickMemo, detail: detail, modal: modal)
    }

    /// 빠른 메모, 할 일 상세, 다른 관리 모달이 떠 있으면 관리 모달을 올리지 않는다(시트 위의 시트는 없다).
    static func canOpenModal(quickMemo: Bool, detail: Bool, current: MacModal?) -> Bool {
      !sheetShown(quickMemo: quickMemo, detail: detail, modal: current)
    }
  }

  /// 카테고리·루틴 모달 안의 목록↔편집 전환 상태. 편집 중인 항목 하나가 상태의 전부다(없으면 목록).
  /// 편집에서 돌아올 때 그 줄을 목록에서 보이게 하려고 `reveal`에 마지막으로 고친 항목의 id를 남긴다.
  struct ManageEditFlow<Item: Identifiable> {
    private(set) var editing: Item?
    private(set) var reveal: Item.ID?

    var isEditing: Bool { editing != nil }

    /// 항목(새 초안이든 기존이든)의 편집 화면으로 간다.
    mutating func edit(_ item: Item) {
      editing = item
    }

    /// 목록으로 돌아온다(저장했든 뒤로 갔든). 돌아온 목록은 방금 고친 줄로 스크롤한다.
    mutating func finish() {
      if let editing { reveal = editing.id }
      editing = nil
    }
  }

  /// 편집 화면의 저장 규칙.
  enum ManageEditRules {
    /// 이름·제목이 비어 있지 않을 때만 저장할 수 있다(공백뿐도 빈 것으로 본다).
    static func canSave(text: String) -> Bool {
      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
  }

  /// 편집 화면에 들어올 때의 포커스.
  enum MacEditFocus {
    /// 화면이 바뀌는 페이드(0.15초)가 끝나 입력이 자리를 잡은 뒤에 포커스를 준다.
    static let delay: Duration = .milliseconds(200)
    /// 시트가 올라와 키 창이 된 뒤에 포커스를 준다(빠른 메모와 같은 값).
    static let sheetDelay: Duration = .milliseconds(350)

    /// 새 항목은 빈 칸이라 옮길 것이 없고, 기존 항목은 커서를 글 끝에 둔다.
    static func placesCaretAtEnd(isNew: Bool) -> Bool { !isNew }

    /// 지연이 끝난 뒤 처음 칸에 포커스를 줘도 되는가. 그 사이 화면이 사라져 `.task`가 취소됐으면(닫힌 뒤 메인 창 입력 칸의 커서를 건드리지 않게),
    /// 또는 사용자가 이미 다른 칸에 포커스를 줬으면(그 칸에서 끌어오지 않게) 주지 않는다.
    static func shouldGrabFocus(isCancelled: Bool, otherFieldFocused: Bool) -> Bool {
      !isCancelled && !otherFieldFocused
    }

    /// 지금 포커스를 가진 글 칸의 커서를 글 끝으로 옮긴다(`TextSelection`은 맥 15부터라 AppKit으로 한다).
    @MainActor
    static func moveCaretToEnd() {
      guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
      editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    }
  }
#endif
