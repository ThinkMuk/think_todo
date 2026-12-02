import Foundation

/// 할 일을 넣을 카테고리를 고르는 곳(아래 입력창의 칩, 섹션 머리글의 +)이 쓰는 순수 계산.
enum AddCategory {
  /// 칩 메뉴의 한 항목. `id`가 nil이면 미분류.
  struct Option: Identifiable, Equatable {
    let id: UUID?
    let name: String
    /// 저장된 색(hex). 미분류는 nil.
    let colorHex: String?
  }

  static let uncategorizedName = "미분류"

  /// 칩 메뉴의 항목: 맨 위 "미분류", 그 아래 `categories` 순서 그대로(뷰모델이 읽은, 삭제되지 않은 카테고리 전부).
  /// 상세 화면의 카테고리 고르기와 같은 목록이다.
  static func options(from categories: [TodoCategory]) -> [Option] {
    [Option(id: nil, name: uncategorizedName, colorHex: nil)]
      + categories.map { Option(id: $0.id, name: $0.name, colorHex: $0.color) }
  }

  /// 맥 칩 메뉴의 한 줄: 항목과 체크 표시(고른 항목 하나에만 붙는다).
  struct MenuItem: Identifiable, Equatable {
    let option: Option
    let isChecked: Bool

    var id: UUID? { option.id }
  }

  /// 맥 칩 메뉴의 줄들. 순서는 `options(from:)`와 같고, 고른 값이 목록에 없으면(지워진 카테고리) 미분류에 체크한다.
  static func menuItems(from categories: [TodoCategory], selection: UUID?) -> [MenuItem] {
    let chosen = resolved(selection, in: categories)
    return options(from: categories).map { MenuItem(option: $0, isChecked: $0.id == chosen) }
  }

  /// 고른 id를 실제로 쓸 값으로 바꾼다. 목록에 없으면(다른 곳에서 지워진 카테고리) 미분류(nil)다.
  /// 없는 카테고리 id로 할 일을 만들지 않도록 추가 직전에 이 값을 쓴다.
  static func resolved(_ id: UUID?, in categories: [TodoCategory]) -> UUID? {
    guard let id, categories.contains(where: { $0.id == id }) else { return nil }
    return id
  }

  /// 칩에 보일 항목. 고른 값이 목록에 없으면 미분류.
  static func option(for id: UUID?, in categories: [TodoCategory]) -> Option {
    let target = resolved(id, in: categories)
    return options(from: categories).first { $0.id == target } ?? Option(id: nil, name: uncategorizedName, colorHex: nil)
  }

  /// 섹션 머리글 + 버튼의 접근성 이름이자 열린 입력 줄의 자리 표시 글자. 이름이 없으면(미분류 섹션) "미분류".
  static func sectionAddLabel(categoryName: String?) -> String {
    "\(categoryName ?? uncategorizedName)에 할 일 추가"
  }
}
