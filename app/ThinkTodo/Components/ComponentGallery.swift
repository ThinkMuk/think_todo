#if DEBUG
// 갤러리는 디버그 빌드에만 들어간다. 릴리스 빌드에는 이 파일의 어떤 타입도 없다.
import Foundation
import SwiftUI
import ThinkTodoCore

// 테마와 컴포넌트를 한눈에 보는 갤러리. 앱 화면이 아니라 디자인 검토용이다.
// 실행 인자 `-gallery`로 앱 대신 띄우고, `-gallery <섹션>`이면 그 섹션 하나만 보인다.
// 섹션 하나는 iPhone SE(375x667pt, 상태 바를 뺀 약 640pt) 한 화면에 들어가게 나눴다.

/// 갤러리에서 고를 수 있는 섹션. rawValue가 실행 인자의 섹션 이름이다.
enum GallerySection: String, CaseIterable {
  case colorsSurfaces, colorsText, colorsCategory
  case type
  case buttons, buttonStates
  case fields, fieldsMemo
  case rows, rowsMore, briefing
  case calendar, calendarWidths, calendarCells
  case actions
  case navigation
  case macPointer
  case macBoard, macReading, macJobs

  var title: String {
    switch self {
    case .colorsSurfaces: "색 · 면과 선"
    case .colorsText: "색 · 글자와 강조"
    case .colorsCategory: "색 · 카테고리 보정"
    case .type: "글자"
    case .buttons: "버튼"
    case .buttonStates: "버튼 상태"
    case .fields: "입력"
    case .fieldsMemo: "메모 입력"
    case .rows: "목록 행"
    case .rowsMore: "목록 행 · 완료와 루틴 후보"
    case .briefing: "오늘 브리핑"
    case .calendar: "달력 칸"
    case .calendarWidths: "달력 칸 · 폭별"
    case .calendarCells: "달력 칸 · 한 칸 폭"
    case .actions: "아이콘 동작"
    case .navigation: "내비게이션"
    case .macPointer: "맥 포인터"
    case .macBoard: "맥 보드"
    case .macReading: "맥 보드 · 읽을거리"
    case .macJobs: "맥 보드 · 채용"
    }
  }
}

/// 실행 인자에서 읽은 갤러리 요청.
enum GalleryRequest: Equatable {
  /// 전체.
  case all
  /// 한 섹션만.
  case section(GallerySection)

  var section: GallerySection? {
    switch self {
    case .all: nil
    case .section(let section): section
    }
  }
}

/// 디자인 시스템 갤러리. `section`이 nil이면 전체를 늘어놓고, 있으면 그 섹션만 보인다.
struct ComponentGallery: View {
  private let section: GallerySection?

  init(section: GallerySection? = nil) {
    self.section = section
  }

  /// 실행 인자에 `-gallery`가 없으면 nil. 있으면 바로 뒤 인자가 섹션 이름일 때 그 섹션, 아니면(없거나 모르는 이름) 전체.
  nonisolated static func requested(in arguments: [String]) -> GalleryRequest? {
    guard let flag = arguments.firstIndex(of: "-gallery") else { return nil }
    let next = arguments.index(after: flag)
    guard next < arguments.endIndex, let section = GallerySection(rawValue: arguments[next]) else {
      return .all
    }
    return .section(section)
  }

  var body: some View {
    ScrollView {
      if let section {
        GallerySectionView(section: section)
          .padding(DesignTokens.Space.md)
      } else {
        // 좁은 폭은 한 열, 넓은 폭은 여러 열이 된다.
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 340), spacing: DesignTokens.Space.xl, alignment: .top)],
          alignment: .leading, spacing: DesignTokens.Space.xl
        ) {
          ForEach(GallerySection.allCases, id: \.self) { section in
            GallerySectionView(section: section)
          }
        }
        .padding(DesignTokens.Space.md)
      }
    }
    .scrollBounceBehavior(.basedOnSize)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    .preferredColorScheme(.dark)
    .tint(DesignTokens.Palette.navTint)
  }
}

/// 실행 인자에 `-gallery`가 있으면 앱 화면 대신 갤러리를 보인다.
private struct GalleryLauncher: ViewModifier {
  func body(content: Content) -> some View {
    if let request = ComponentGallery.requested(in: ProcessInfo.processInfo.arguments) {
      ComponentGallery(section: request.section)
    } else {
      content
    }
  }
}

extension View {
  /// `-gallery` 실행 인자가 있으면 이 화면을 갤러리로 바꾼다.
  func launchesGalleryOnRequest() -> some View {
    modifier(GalleryLauncher())
  }
}

#Preview("갤러리") {
  ComponentGallery()
}

#Preview("넓은 폭") {
  ComponentGallery()
    .frame(width: 1100, height: 800)
}

#Preview("달력 칸 · 넓은 폭") {
  ComponentGallery(section: .calendarWidths)
    .frame(width: 1100, height: 800)
}

// MARK: - 섹션 틀

/// 섹션 제목 + 내용.
private struct GallerySectionView: View {
  let section: GallerySection

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      Text(section.title)
        .font(DesignTokens.Typography.title)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .accessibilityAddTraits(.isHeader)
      content
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
  }

  @ViewBuilder
  private var content: some View {
    switch section {
    case .colorsSurfaces: ColorsSurfacesSection()
    case .colorsText: ColorsTextSection()
    case .colorsCategory: ColorsCategorySection()
    case .type: TypeSection()
    case .buttons: ButtonsSection()
    case .buttonStates: ButtonStatesSection()
    case .fields: FieldsSection()
    case .fieldsMemo: FieldsMemoSection()
    case .rows: RowsSection()
    case .rowsMore: RowsMoreSection()
    case .briefing: BriefingSection()
    case .calendar: CalendarSection()
    case .calendarWidths: CalendarWidthsSection()
    case .calendarCells: CalendarCellsSection()
    case .actions: ActionsSection()
    case .navigation: NavigationSection()
    case .macPointer: MacPointerSection()
    case .macBoard: MacBoardSection()
    case .macReading: MacReadingSection()
    case .macJobs: MacJobsSection()
    }
  }
}

/// 작은 설명 글자.
private struct GalleryCaption: View {
  private let text: String

  init(_ text: String) {
    self.text = text
  }

  var body: some View {
    Text(text)
      .font(DesignTokens.Typography.micro)
      .foregroundStyle(DesignTokens.Palette.textSecondary)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// `#RRGGBB`.
private func hexText(_ hex: UInt32) -> String {
  String(format: "#%06X", hex)
}

// MARK: - 색

/// 팔레트 견본 하나.
private struct Swatch: Identifiable {
  let name: String
  let hex: UInt32
  let color: Color
  var id: String { name }
}

private struct SwatchCell: View {
  let swatch: Swatch

  var body: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      RoundedRectangle(cornerRadius: DesignTokens.Radius.chip)
        .fill(swatch.color)
        .overlay(
          RoundedRectangle(cornerRadius: DesignTokens.Radius.chip)
            .strokeBorder(DesignTokens.Palette.line, lineWidth: 1)
        )
        .frame(width: 40, height: 40)
      VStack(alignment: .leading, spacing: 0) {
        Text(swatch.name)
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
        Text(hexText(swatch.hex))
          .font(DesignTokens.Typography.micro)
          .monospacedDigit()
          .foregroundStyle(DesignTokens.Palette.textSecondary)
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
  }
}

/// 면과 선 12색.
private struct ColorsSurfacesSection: View {
  private var swatches: [Swatch] {
    typealias Hex = DesignTokens.Palette.Hex
    typealias Palette = DesignTokens.Palette
    return [
      Swatch(name: "canvas", hex: Hex.canvas, color: Palette.canvas),
      Swatch(name: "surface", hex: Hex.surface, color: Palette.surface),
      Swatch(name: "raised", hex: Hex.raised, color: Palette.raised),
      Swatch(name: "line", hex: Hex.line, color: Palette.line),
      Swatch(name: "lineStrong", hex: Hex.lineStrong, color: Palette.lineStrong),
      Swatch(name: "selectedFill", hex: Hex.selectedFill, color: Palette.selectedFill),
      Swatch(name: "brand", hex: Hex.brand, color: Palette.brand),
      Swatch(name: "brandPressed", hex: Hex.brandPressed, color: Palette.brandPressed),
      Swatch(name: "brandSoft", hex: Hex.brandSoft, color: Palette.brandSoft),
      Swatch(name: "brandSoftPressed", hex: Hex.brandSoftPressed, color: Palette.brandSoftPressed),
      Swatch(name: "dangerSoft", hex: Hex.dangerSoft, color: Palette.dangerSoft),
      Swatch(name: "dangerSoftPressed", hex: Hex.dangerSoftPressed, color: Palette.dangerSoftPressed),
    ]
  }

  var body: some View {
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: DesignTokens.Space.xs), count: 2),
      alignment: .leading, spacing: DesignTokens.Space.xs
    ) {
      ForEach(swatches) { SwatchCell(swatch: $0) }
    }
  }
}

/// 글자색 견본: 그 글자가 놓이는 면 위에서, 대비 비율과 함께.
private struct ColorsTextSection: View {
  private struct Sample: Identifiable {
    let name: String
    let foreground: UInt32
    let foregroundColor: Color
    let backgroundName: String
    let background: UInt32
    let backgroundColor: Color
    var id: String { name }
  }

  private var samples: [Sample] {
    typealias Hex = DesignTokens.Palette.Hex
    typealias Palette = DesignTokens.Palette
    return [
      Sample(
        name: "textPrimary", foreground: Hex.textPrimary, foregroundColor: Palette.textPrimary,
        backgroundName: "surface", background: Hex.surface, backgroundColor: Palette.surface),
      Sample(
        name: "textSecondary", foreground: Hex.textSecondary, foregroundColor: Palette.textSecondary,
        backgroundName: "surface", background: Hex.surface, backgroundColor: Palette.surface),
      Sample(
        name: "textMuted", foreground: Hex.textMuted, foregroundColor: Palette.textMuted,
        backgroundName: "surface", background: Hex.surface, backgroundColor: Palette.surface),
      Sample(
        name: "brandBright", foreground: Hex.brandBright, foregroundColor: Palette.brandBright,
        backgroundName: "surface", background: Hex.surface, backgroundColor: Palette.surface),
      Sample(
        name: "done", foreground: Hex.done, foregroundColor: Palette.done,
        backgroundName: "surface", background: Hex.surface, backgroundColor: Palette.surface),
      Sample(
        name: "danger", foreground: Hex.danger, foregroundColor: Palette.danger,
        backgroundName: "surface", background: Hex.surface, backgroundColor: Palette.surface),
      Sample(
        name: "highlight", foreground: Hex.highlight, foregroundColor: Palette.highlight,
        backgroundName: "surface", background: Hex.surface, backgroundColor: Palette.surface),
      Sample(
        name: "onBrand", foreground: Hex.onBrand, foregroundColor: Palette.onBrand,
        backgroundName: "brand", background: Hex.brand, backgroundColor: Palette.brand),
      Sample(
        name: "onHighlight", foreground: Hex.onHighlight, foregroundColor: Palette.onHighlight,
        backgroundName: "highlight", background: Hex.highlight, backgroundColor: Palette.highlight),
    ]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
      ForEach(samples) { sample in
        HStack(spacing: DesignTokens.Space.sm) {
          Text("가나다 Aa 123")
            .font(DesignTokens.Typography.body)
            .foregroundStyle(sample.foregroundColor)
            .lineLimit(1)
            .padding(.horizontal, DesignTokens.Space.sm)
            .frame(width: 150, height: 40, alignment: .leading)
            .background(sample.backgroundColor, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.chip))
          VStack(alignment: .leading, spacing: 0) {
            Text(sample.name)
              .font(DesignTokens.Typography.caption)
              .foregroundStyle(DesignTokens.Palette.textPrimary)
            Text(
              "\(hexText(sample.foreground)) · \(sample.backgroundName) 위 "
                + String(
                  format: "%.1f:1",
                  DesignTokens.ColorMath.contrastRatio(sample.foreground, sample.background))
            )
            .font(DesignTokens.Typography.micro)
            .monospacedDigit()
            .foregroundStyle(DesignTokens.Palette.textSecondary)
          }
          Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
      }
    }
  }
}

/// 카테고리 색 보정: 저장된 원색 점과, 읽히게 보정한 섹션 제목을 나란히.
private struct ColorsCategorySection: View {
  private let items: [(name: String, hex: String, done: Int, total: Int)] = [
    ("짙은 초록", "#43654B", 1, 3),
    ("남색", "#1A2B3C", 0, 2),
    ("검정", "#000000", 4, 5),
    ("빨강", "#EB5757", 2, 2),
    ("노랑", "#F2C94C", 3, 7),
  ]

  /// 저장된 `#RRGGBB`를 보정 없이 그린 색(견본이라 어두운 색도 그대로 보인다).
  private static func storedColor(_ hex: String) -> Color {
    let rgb = DesignTokens.rgb(fromHex: hex) ?? 0
    return Color(
      .sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
      blue: Double(rgb & 0xFF) / 255, opacity: 1)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
      GalleryCaption("왼쪽은 저장된 원색, 오른쪽은 면(surface) 위에서 읽히게 보정한 제목")
      SurfaceCard {
        VStack(spacing: DesignTokens.Space.sm) {
          ForEach(items, id: \.hex) { item in
            HStack(spacing: DesignTokens.Space.sm) {
              HStack(spacing: DesignTokens.Space.xs) {
                Circle()
                  .fill(Self.storedColor(item.hex))
                  .overlay(Circle().strokeBorder(DesignTokens.Palette.line, lineWidth: 1))
                  .frame(width: 14, height: 14)
                Text(item.hex)
                  .font(DesignTokens.Typography.micro)
                  .monospacedDigit()
                  .foregroundStyle(DesignTokens.Palette.textSecondary)
              }
              .frame(width: 92, alignment: .leading)
              Image(systemName: "arrow.right")
                .font(DesignTokens.Typography.micro)
                .foregroundStyle(DesignTokens.Palette.textMuted)
                .accessibilityHidden(true)
              CategorySectionHeader(
                name: item.name, colorHex: item.hex, done: item.done, total: item.total,
                background: DesignTokens.Palette.Hex.surface)
            }
          }
        }
      }
    }
  }
}

// MARK: - 글자

private struct TypeSection: View {
  private struct Sample: Identifiable {
    let name: String
    let detail: String
    let font: Font
    let text: String
    var id: String { name }
  }

  private var samples: [Sample] {
    typealias Typography = DesignTokens.Typography
    return [
      Sample(name: "display", detail: "largeTitle bold", font: Typography.display, text: "오늘 3개 남음"),
      Sample(name: "title", detail: "title2 bold", font: Typography.title, text: "이번 주 할 일"),
      Sample(name: "heading", detail: "headline bold", font: Typography.heading, text: "공부 · 2/5"),
      Sample(name: "body", detail: "body", font: Typography.body, text: "영어 단어 30개 외우기"),
      Sample(name: "bodyStrong", detail: "body semibold", font: Typography.bodyStrong, text: "수학 문제집 3장 풀기"),
      Sample(name: "label", detail: "subheadline semibold", font: Typography.label, text: "섹션 제목, 중간 버튼 글자"),
      Sample(name: "caption", detail: "footnote", font: Typography.caption, text: "어제 만든 할 일 · 메모 있음"),
      Sample(name: "micro", detail: "caption2 semibold", font: Typography.micro, text: "14 오늘 · 2/5"),
      Sample(name: "number", detail: "title rounded bold, 고정폭 숫자", font: Typography.number, text: "12 / 30"),
    ]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
      ForEach(samples) { sample in
        VStack(alignment: .leading, spacing: 0) {
          Text("\(sample.name) · \(sample.detail)")
            .font(DesignTokens.Typography.micro)
            .foregroundStyle(DesignTokens.Palette.textMuted)
          Text(sample.text)
            .font(sample.font)
            .monospacedDigit()
            .foregroundStyle(DesignTokens.Palette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
      }
    }
  }
}

// MARK: - 버튼

/// 4종 버튼 한 줄(같은 크기).
@MainActor
private func buttonRow(_ size: AppButtonStyle.Size, label: String, disabled: Bool = false) -> some View {
  VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
    GalleryCaption(label)
    HStack(spacing: DesignTokens.Space.xs) {
      Button("저장") {}.buttonStyle(.app(.primary, size: size))
      Button("보조") {}.buttonStyle(.app(.secondary, size: size))
      Button("글자") {}.buttonStyle(.app(.plain, size: size))
      Button("삭제") {}.buttonStyle(.app(.destructive, size: size))
    }
    .disabled(disabled)
  }
}

private struct ButtonsSection: View {
  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      buttonRow(.large, label: "큰 버튼 · 높이 54")
      buttonRow(.medium, label: "중간 버튼 · 높이 44")
      buttonRow(.compact, label: "작은 버튼 · 높이 36 (터치 영역 44)")
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("너비 가득 · 취소 / 저장")
        HStack(spacing: DesignTokens.Space.xs) {
          Button("취소") {}.buttonStyle(.app(.secondary, fullWidth: true))
          Button("저장") {}.buttonStyle(.app(.primary, fullWidth: true))
        }
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("아이콘 버튼 · 보이는 원 36, 터치 영역 44 (neutral / brand / danger)")
        HStack(spacing: DesignTokens.Space.sm) {
          IconButton(.reorder, tone: .neutral) {}
          IconButton(.routineAdd, tone: .brand) {}
          IconButton(.delete, tone: .danger) {}
        }
      }
    }
  }
}

/// 눌림 상태를 그린 정적 견본(실제로 누를 수 없으니 그림만 같다). 색은 실제 버튼과 같은 `AppButtonStyle.appearance`에서 받는다.
private struct PressedButtonSample: View {
  let kind: AppButtonStyle.Kind
  let title: String

  var body: some View {
    let appearance = AppButtonStyle.appearance(kind: kind, isPressed: true, isEnabled: true)
    Text(title)
      .font(DesignTokens.Typography.bodyStrong)
      .foregroundStyle(appearance.foreground)
      .lineLimit(1)
      .fixedSize(horizontal: true, vertical: false)
      .padding(.horizontal, DesignTokens.Space.lg)
      .frame(height: DesignTokens.Size.controlLarge)
      .background(appearance.background, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
      .opacity(appearance.opacity)
      .scaleEffect(kind == .primary ? 0.98 : 1)
  }
}

private struct ButtonStatesSection: View {
  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      buttonRow(.large, label: "비활성 · 큰 버튼 (글자는 textMuted, 주 버튼은 raised 면, 나머지는 자기 면)", disabled: true)
      buttonRow(.compact, label: "비활성 · 작은 버튼", disabled: true)
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("눌림 · 정적 견본 (주 버튼은 0.98배, 글자 버튼은 투명도 0.6)")
        HStack(spacing: DesignTokens.Space.xs) {
          PressedButtonSample(kind: .primary, title: "저장")
          PressedButtonSample(kind: .secondary, title: "보조")
          PressedButtonSample(kind: .plain, title: "글자")
          PressedButtonSample(kind: .destructive, title: "삭제")
        }
        .accessibilityHidden(true)
      }
      GalleryCaption("눌림은 실제로 누를 수 없어서, 눌렸을 때와 같은 색을 쓴 그림이다.")
    }
  }
}

// MARK: - 입력

private struct FieldsSection: View {
  @State private var quickEmpty = ""
  @State private var quickFilled = "영어 단어 30개 외우기"
  @State private var titleEmpty = ""
  @State private var titleFilled = "아침 운동"
  @State private var secretFilled = "gallery-sample"
  @State private var chipUncategorized: UUID?
  @State private var chipLong: UUID? = FieldsSection.sampleCategories[1].id
  @State private var chipText = ""

  private static let sampleStamp = Date(timeIntervalSince1970: 1_790_000_000)
  /// 칩 견본용 카테고리: 짧은 이름과, 칩 폭(144)을 넘어 말줄임되는 긴 이름.
  private static let sampleCategories: [TodoCategory] = [
    TodoCategory(
      id: UUID(), name: "운동", color: "#43654B", sortOrder: 0, createdAt: sampleStamp, updatedAt: sampleStamp),
    TodoCategory(
      id: UUID(), name: "아주 길고 긴 카테고리 이름 예시", color: "#56CCF2", sortOrder: 1, createdAt: sampleStamp,
      updatedAt: sampleStamp),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("할 일 추가 · 빈 것 (추가 버튼 비활성)")
        QuickAddField(text: $quickEmpty, onSubmit: { quickEmpty = "" })
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("할 일 추가 · 글자 있는 것")
        QuickAddField(text: $quickFilled, onSubmit: { quickFilled = "" })
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("할 일 추가 · 카테고리 칩이 들어간 한 캡슐 · 미분류 (기본, 칩 터치 영역 44)")
        QuickAddField(text: $chipText, onSubmit: { chipText = "" }) {
          CategoryChip(categories: Self.sampleCategories, selection: $chipUncategorized)
        }
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("카테고리 칩 · 긴 이름은 폭 144 안에서 끝을 줄인다")
        QuickAddField(text: $chipText, onSubmit: { chipText = "" }) {
          CategoryChip(categories: Self.sampleCategories, selection: $chipLong)
        }
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("섹션에 열린 입력 줄 · 머리글의 +로 열고 빈 return이나 포커스를 잃으면 닫힌다")
        QuickAddField(AddCategory.sectionAddLabel(categoryName: "운동"), text: $chipText, onSubmit: { chipText = "" })
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("밑줄 입력 · 빈 것")
        UnderlineField("제목", text: $titleEmpty)
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("밑줄 입력 · 글자 있는 것")
        UnderlineField("제목", text: $titleFilled)
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("밑줄 입력 · 가린 입력 (키·비밀번호용)")
        UnderlineField("키", text: $secretFilled, isSecure: true)
      }
    }
  }
}

private struct FieldsMemoSection: View {
  @State private var memoEmpty = ""
  @State private var memoFilled =
    "시험 범위는 3장부터 6장까지.\n연습 문제를 먼저 풀고 틀린 것만 노트에 다시 정리한다.\n금요일까지 끝내기.\n모르는 개념은 교수님 면담 때 물어보기."

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("메모 · 빈 것 (최소 3줄)")
        MemoField(text: $memoEmpty)
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("메모 · 글자 있는 것 (줄이 늘면 같이 커진다)")
        MemoField(text: $memoFilled)
      }
    }
  }
}

// MARK: - 행

/// 갤러리용 할 일 행: 체크 + 제목(+ 메모 표시).
private struct SampleTodoRow: View {
  let title: String
  var isDone = false
  var hasMemo = false
  var isSelected = false
  var colorHex: String?
  /// 맥 포인터가 올라온 모습을 정지 그림으로 보인다.
  var forcedHover = false

  var body: some View {
    ListRowFrame(isSelected: isSelected, forcedHover: forcedHover) {
      // 선택된 행은 체크가 selectedFill 위에 놓이므로 그 면을 기준으로 색을 보정한다.
      CheckToggle(
        isDone: isDone, colorHex: colorHex,
        background: isSelected ? DesignTokens.Palette.Hex.selectedFill : DesignTokens.Palette.Hex.surface,
        action: {})
    } content: {
      HStack(spacing: DesignTokens.Space.xs) {
        Text(title)
          .font(DesignTokens.Typography.body)
          .foregroundStyle(isDone ? DesignTokens.Palette.textSecondary : DesignTokens.Palette.textPrimary)
          .strikethrough(isDone)
          .lineLimit(2)
        if hasMemo { MemoIndicator() }
      }
    }
  }
}

/// 카드 안 맨 위의 카테고리 제목(행 내용과 왼쪽 선이 같다: 둘 다 카드 여백 바로 안쪽에서 시작한다).
@MainActor
private func cardHeader(name: String?, colorHex: String?, done: Int, total: Int) -> some View {
  CategorySectionHeader(
    name: name, colorHex: colorHex, done: done, total: total,
    background: DesignTokens.Palette.Hex.surface
  )
  .padding(.bottom, DesignTokens.Space.xxs)
}

/// 체크(44)와 간격(sm) 뒤, 곧 제목 글자부터 시작하는 구분선 들여쓰기.
private let rowHairlineInset = DesignTokens.Size.hitTarget + DesignTokens.Space.sm

/// 목록 행을 담는 카드. 행 선택 면이 행 내용보다 8pt 더 나오므로 카드 여백은 md(16)다.
private let rowsCardPadding = DesignTokens.Space.md

private struct RowsSection: View {
  var body: some View {
    VStack(spacing: DesignTokens.Space.md) {
      GalleryCaption("섹션 머리글 + · 보이는 글자 없음, 터치 영역 44, 완료/전체 오른쪽에 붙는다")
        .frame(maxWidth: .infinity, alignment: .leading)
      SurfaceCard(.surface, padding: rowsCardPadding) {
        VStack(spacing: 0) {
          HStack(spacing: 0) {
            CategorySectionHeader(
              name: "운동", colorHex: "#43654B", done: 1, total: 3, background: DesignTokens.Palette.Hex.surface)
            SectionAddButton(categoryName: "운동") {}
          }
          .frame(minHeight: DesignTokens.Size.hitTarget)
          SampleTodoRow(title: "러닝 30분", colorHex: "#43654B")
        }
      }
      SurfaceCard(.surface, padding: rowsCardPadding) {
        VStack(spacing: 0) {
          cardHeader(name: "공부", colorHex: "#56CCF2", done: 2, total: 5)
          SampleTodoRow(title: "영어 단어 30개 외우기", colorHex: "#56CCF2")
          Hairline(leadingInset: rowHairlineInset)
          SampleTodoRow(title: "수학 문제집 3장 풀기", isDone: true, colorHex: "#56CCF2")
          Hairline(leadingInset: rowHairlineInset)
          SampleTodoRow(title: "독서 모임 준비", hasMemo: true, colorHex: "#56CCF2")
        }
      }
      SurfaceCard(.surface, padding: rowsCardPadding) {
        VStack(spacing: 0) {
          cardHeader(name: nil, colorHex: nil, done: 0, total: 2)
          SampleTodoRow(title: "장보기", isSelected: true)
          Hairline(leadingInset: rowHairlineInset)
          SampleTodoRow(title: "약국에서 비타민과 마스크를 사고 우체국에 들러 택배 찾아오기")
        }
      }
    }
  }
}

private struct RowsMoreSection: View {
  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      SurfaceCard(.surface, padding: rowsCardPadding) {
        VStack(spacing: 0) {
          cardHeader(name: "운동", colorHex: "#43654B", done: 3, total: 3)
          SampleTodoRow(title: "러닝 30분", isDone: true, colorHex: "#43654B")
          Hairline(leadingInset: rowHairlineInset)
          SampleTodoRow(title: "스트레칭 10분", isDone: true, colorHex: "#43654B")
          Hairline(leadingInset: rowHairlineInset)
          SampleTodoRow(title: "푸시업 20개", isDone: true, colorHex: "#43654B")
        }
      }
      GalleryCaption("루틴 후보 행 · 오늘은 쉬기(글자) / 추가(보조)")
      SurfaceCard(.surface, padding: rowsCardPadding) {
        VStack(spacing: 0) {
          candidateRow("스트레칭")
          Hairline(leadingInset: rowHairlineInset)
          candidateRow("영어 단어")
        }
      }
    }
  }

  private func candidateRow(_ title: String) -> some View {
    ListRowFrame {
      Image(systemName: "repeat")
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textMuted)
        .frame(width: DesignTokens.Size.hitTarget)
        .accessibilityHidden(true)
    } content: {
      Text(title)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .lineLimit(2)
    } trailing: {
      HStack(spacing: DesignTokens.Space.xxs) {
        IconButton(.routineSkip) {}
        IconButton(.routineAdd, tone: .brand) {}
      }
    }
  }
}

/// 오늘 브리핑: 한 줄 요약, 상태 머리글(고정 / 접힘·펼침), 행 4종. 행은 canvas 위에 바로 놓인다(카드 안이 아니다).
private struct BriefingSection: View {
  @State private var isDoneExpanded = true

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      BriefingSummaryLine("오늘 1개 남았고, 밀린 일이 2개 있어요.")
      GalleryCaption("머리글 · 고정 / 눌러서 접고 펼침")
      VStack(spacing: 0) {
        StatusSectionHeader("밀린 일", count: 2)
        BriefingRow(
          title: "영어 단어 30개 외우기", isDone: false, hasMemo: true, colorHex: "#56CCF2",
          detail: BriefingRowDetail(date: CalendarDate(year: 2026, month: 11, day: 29), categoryName: "공부"),
          onToggle: {})
        Hairline(leadingInset: rowHairlineInset)
        BriefingRow(
          title: "약국에서 비타민과 마스크를 사고 우체국에 들러 택배 찾아오기", isDone: false, hasMemo: false, colorHex: nil,
          detail: BriefingRowDetail(date: CalendarDate(year: 2026, month: 11, day: 28), categoryName: nil),
          onToggle: {})
        StatusSectionHeader("오늘 남은 일", count: 1)
        BriefingRow(
          title: "러닝 30분", isDone: false, hasMemo: false, colorHex: "#43654B",
          detail: BriefingRowDetail(date: nil, categoryName: "운동"), onToggle: {})
        StatusSectionHeader("끝낸 일", count: 1, isExpanded: isDoneExpanded) { isDoneExpanded.toggle() }
        if isDoneExpanded {
          BriefingRow(
            title: "스트레칭 10분", isDone: true, hasMemo: false, colorHex: "#43654B",
            detail: BriefingRowDetail(date: nil, categoryName: "운동"), onToggle: {})
        }
      }
    }
  }
}

// MARK: - 달력 칸

/// 갤러리가 쓰는 한 주 견본.
private struct CalendarSample: Identifiable {
  let day: Int
  let progress: DayProgress?
  var isToday = false
  var isSelected = false
  var isOutsideMonth = false
  var id: Int { day }

  /// 7칸: 다른 달 / 할 일 없음 / 진행 중 / 다 함 / 오늘 / 고른 날(두 자리 개수) / 어두운 카테고리 색.
  static var week: [CalendarSample] {
    [
      CalendarSample(
        day: 30, progress: DayProgress(total: 2, segments: [.init(colorHex: "#56CCF2", done: 1)]),
        isOutsideMonth: true),
      CalendarSample(day: 1, progress: nil),
      CalendarSample(
        day: 2,
        progress: DayProgress(
          total: 5, segments: [.init(colorHex: "#56CCF2", done: 1), .init(colorHex: "#EB5757", done: 1)])),
      CalendarSample(
        day: 3,
        progress: DayProgress(
          total: 4,
          segments: [
            .init(colorHex: "#56CCF2", done: 2), .init(colorHex: "#F2994A", done: 1),
            .init(colorHex: nil, done: 1),
          ])),
      CalendarSample(
        day: 14, progress: DayProgress(total: 3, segments: [.init(colorHex: "#BB6BD9", done: 1)]),
        isToday: true),
      CalendarSample(day: 25, progress: DayProgress(total: 12, segments: []), isSelected: true),
      CalendarSample(
        day: 28, progress: DayProgress(total: 2, segments: [.init(colorHex: "#1A2B3C", done: 1)])),
    ]
  }
}

extension CalendarDayCell.Variant {
  /// 줄 아래 범례.
  fileprivate var legend: String {
    switch self {
    case .countInRing: "링 안 = 남은 개수(다 하면 체크) · 날짜는 링 아래"
    case .ratioBelow: "링 안 = 날짜 · 링 아래 = 완료/전체"
    case .cornerBadge: "링 안 = 날짜 · 오른쪽 위 노란 배지 = 남은 개수"
    }
  }
}

/// 한 주(7칸)를 폭 균등으로 놓은 줄.
private struct CalendarWeekRow: View {
  let variant: CalendarDayCell.Variant

  var body: some View {
    HStack(spacing: 0) {
      ForEach(CalendarSample.week) { sample in
        CalendarDayCell(
          day: sample.day, progress: sample.progress, variant: variant, isToday: sample.isToday,
          isSelected: sample.isSelected, isOutsideMonth: sample.isOutsideMonth
        )
        .frame(maxWidth: .infinity)
        .frame(height: variant.preferredHeight)
      }
    }
  }
}

private struct CalendarSection: View {
  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
      ForEach(CalendarDayCell.Variant.allCases, id: \.self) { variant in
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          Text(variant.title)
            .font(DesignTokens.Typography.label)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
          CalendarWeekRow(variant: variant)
          GalleryCaption(variant.legend)
        }
      }
      GalleryCaption("칸 순서: 30 다른 달 · 1 할 일 없음 · 2 진행 2/5 · 3 다 함 4/4 · 14 오늘 1/3 · 25 고른 날 0/12 · 28 어두운 색 1/2")
    }
  }
}

/// 같은 주 줄을 컨테이너 폭별로. 폭이 모자란 큰 컨테이너는 뺀다.
private struct CalendarWidthsSection: View {
  var body: some View {
    ViewThatFits(in: .horizontal) {
      blocks(fixedWidths: [320, 560, 900])
      blocks(fixedWidths: [320, 560])
      blocks(fixedWidths: [320])
    }
  }

  private func blocks(fixedWidths: [CGFloat]) -> some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      ForEach(fixedWidths, id: \.self) { width in
        block(label: "폭 \(Int(width)) · 칸 " + String(format: "%.1f", Double(width) / 7), width: width)
      }
      block(label: "화면 폭에 맞춤 · 칸 = 폭 ÷ 7", width: nil)
    }
  }

  /// 위에서부터 A, B, C.
  private func block(label: String, width: CGFloat?) -> some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      GalleryCaption(label + " · 위에서부터 A, B, C")
      ForEach(CalendarDayCell.Variant.allCases, id: \.self) { variant in
        CalendarWeekRow(variant: variant)
      }
    }
    .frame(width: width)
  }
}

/// 칸 하나를 폭 46 / 80 / 128로. 칸 가장자리에 1pt 테두리만 둘러 칸 안 정렬이 보이게 한다(면은 깔지 않는다).
private struct CalendarCellsSection: View {
  private let widths: [CGFloat] = [46, 80, 128]

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      HStack(spacing: DesignTokens.Space.md) {
        ForEach(widths, id: \.self) { width in
          Text("폭 \(Int(width))")
            .font(DesignTokens.Typography.micro)
            .foregroundStyle(DesignTokens.Palette.textSecondary)
            .frame(width: width)
        }
      }
      ForEach(CalendarDayCell.Variant.allCases, id: \.self) { variant in
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          GalleryCaption(variant.title)
          cells(
            variant, day: 14, isToday: true, isSelected: false,
            progress: DayProgress(
              total: 5, segments: [.init(colorHex: "#56CCF2", done: 1), .init(colorHex: "#EB5757", done: 1)]))
          cells(
            variant, day: 25, isToday: false, isSelected: true,
            progress: DayProgress(total: 12, segments: []))
        }
      }
    }
  }

  private func cells(
    _ variant: CalendarDayCell.Variant, day: Int, isToday: Bool, isSelected: Bool, progress: DayProgress
  ) -> some View {
    HStack(spacing: DesignTokens.Space.md) {
      ForEach(widths, id: \.self) { width in
        CalendarDayCell(
          day: day, progress: progress, variant: variant, isToday: isToday, isSelected: isSelected
        )
        .frame(width: width, height: variant.preferredHeight)
        .overlay(
          RoundedRectangle(cornerRadius: DesignTokens.Radius.chip)
            .strokeBorder(DesignTokens.Palette.line, lineWidth: 1)
        )
      }
    }
  }
}

// MARK: - 아이콘 동작

private struct ActionsSection: View {
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: DesignTokens.Space.sm) {
        header("아이콘").frame(width: DesignTokens.Size.hitTarget)
        header("글자").frame(width: 92, alignment: .leading)
        header("접근성 레이블 · 심벌")
      }
      Hairline()
      ForEach(AppAction.allCases, id: \.self) { action in
        HStack(spacing: DesignTokens.Space.sm) {
          IconButton(action) {}
          Text(action.showsTitle ? action.title : "아이콘만")
            .font(DesignTokens.Typography.label)
            .foregroundStyle(
              action.showsTitle ? DesignTokens.Palette.textPrimary : DesignTokens.Palette.textMuted)
            .frame(width: 92, alignment: .leading)
          VStack(alignment: .leading, spacing: 0) {
            Text(action.accessibilityLabel)
              .font(DesignTokens.Typography.caption)
              .foregroundStyle(DesignTokens.Palette.textSecondary)
            Text(action.symbolName)
              .font(DesignTokens.Typography.micro)
              .foregroundStyle(DesignTokens.Palette.textMuted)
          }
          Spacer(minLength: 0)
        }
        Hairline()
      }
    }
  }

  private func header(_ text: String) -> some View {
    Text(text)
      .font(DesignTokens.Typography.micro)
      .foregroundStyle(DesignTokens.Palette.textMuted)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.bottom, DesignTokens.Space.xxs)
  }
}

// MARK: - 내비게이션

private struct NavigationSection: View {
  private let sidebarItems: [(title: String, systemImage: String)] = [
    ("오늘", "checklist"), ("달력", "calendar"), ("카테고리", "folder"), ("루틴", "repeat"),
    ("설정", "gearshape"),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.lg) {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("탭 바 · 오늘을 고른 모습 (고른 탭 brandBright, 나머지 textMuted)")
        TabBarSample(selected: 0)
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("사이드바 · 오늘을 고른 모습")
        SurfaceCard(.surface, padding: DesignTokens.Space.xs) {
          VStack(spacing: DesignTokens.Space.xxs) {
            ForEach(Array(sidebarItems.enumerated()), id: \.offset) { index, item in
              SidebarRowLabel(item.title, systemImage: item.systemImage, isSelected: index == 0)
            }
          }
        }
      }
      GalleryCaption(
        "대표색(brand)은 다크 바탕에서 2.7:1이라 꽉 찬 면에만 쓴다. 선택 표시는 brandBright, 노랑은 오늘과 배지 전용이다.")
    }
  }
}

// MARK: - 맥 포인터

/// 맥 포인터 밀도 견본. 버튼 세 크기와 버튼 줄은 어느 기기에서 열어도 맥 값(`Density.pointer`)으로 그린다.
/// 사이드바·목록 행·입력 높이·아이콘 버튼은 실행한 플랫폼의 밀도를 따르므로 맥에서 열어야 맥 값이다.
/// 호버와 키보드 포커스는 정지 그림이다(`forcedHover`, `focusBorderPreview`).
private struct MacPointerSection: View {
  @State private var focusedText = "영어 단어 30개 외우기"
  @State private var idleText = ""

  private static let pointer = DesignTokens.Density.pointer

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      sidebarRows
      listRows
      buttonSizes
      iconButtons
      inputs
      inspectorHeader
      buttonRow
    }
  }

  private var sidebarRows: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      GalleryCaption("사이드바 행 · 보통 / 호버 / 선택 (높이 = 최소 클릭 영역)")
      SurfaceCard(.surface, padding: DesignTokens.Space.xs) {
        VStack(spacing: DesignTokens.Space.xxs) {
          SidebarRowLabel("달력", systemImage: "calendar", isSelected: false)
          SidebarRowLabel("카테고리", systemImage: "folder", isSelected: false, forcedHover: true)
          SidebarRowLabel("오늘", systemImage: "checklist", isSelected: true)
        }
      }
    }
  }

  private var listRows: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      GalleryCaption("목록 행 · 보통 / 호버 / 선택 (호버는 raised 면, 선택 행에는 뜨지 않는다)")
      SurfaceCard(.surface, padding: rowsCardPadding) {
        VStack(spacing: 0) {
          SampleTodoRow(title: "러닝 30분", colorHex: "#43654B")
          Hairline(leadingInset: rowHairlineInset)
          SampleTodoRow(title: "영어 단어 30개 외우기", colorHex: "#56CCF2", forcedHover: true)
          Hairline(leadingInset: rowHairlineInset)
          SampleTodoRow(title: "장보기", isSelected: true)
        }
      }
    }
  }

  @MainActor
  private func sizeRow(_ size: AppButtonStyle.Size, label: String) -> some View {
    let height = Int(size.height(in: Self.pointer))
    return VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      GalleryCaption("\(label) · 높이 \(height)")
      HStack(spacing: DesignTokens.Space.xs) {
        Button("저장") {}.buttonStyle(.app(.primary, size: size, density: Self.pointer))
        Button("보조") {}.buttonStyle(.app(.secondary, size: size, density: Self.pointer))
        Button("글자") {}.buttonStyle(.app(.plain, size: size, density: Self.pointer))
        Button("삭제") {}.buttonStyle(.app(.destructive, size: size, density: Self.pointer))
      }
    }
  }

  private var buttonSizes: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
      sizeRow(.large, label: "큰 버튼")
      sizeRow(.medium, label: "중간 버튼")
      sizeRow(.compact, label: "작은 버튼 (최소 클릭 영역 \(Int(Self.pointer.hitTarget)))")
    }
  }

  private var iconButtons: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      GalleryCaption("아이콘 버튼 · 보통 / 호버 (neutral / brand / danger)")
      HStack(spacing: DesignTokens.Space.sm) {
        IconButton(.reorder, tone: .neutral) {}
        IconButton(.routineAdd, tone: .brand) {}
        IconButton(.delete, tone: .danger) {}
        Rectangle().fill(DesignTokens.Palette.line).frame(width: 1, height: DesignTokens.Size.controlCompact)
        IconButton(.reorder, tone: .neutral, forcedHover: true) {}
        IconButton(.routineAdd, tone: .brand, forcedHover: true) {}
        IconButton(.delete, tone: .danger, forcedHover: true) {}
      }
    }
  }

  private var inputs: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      GalleryCaption("입력 · 키보드 포커스 (brandBright 1.5 테두리) / 포커스 없음")
      QuickAddField(text: $focusedText, onSubmit: {}).focusBorderPreview()
      QuickAddField(text: $idleText, onSubmit: {})
    }
  }

  private var inspectorHeader: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      GalleryCaption("인스펙터 머리 · 작은 \"할 일\" + 닫기, 아래 선 1")
      InspectorHeader {}
        .frame(width: 280)
    }
  }

  private var buttonRow: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      GalleryCaption("설정 버튼 줄 · 중간 크기, 내용 폭, 오른쪽 정렬, 주 버튼이 맨 오른쪽")
      SurfaceCard {
        HStack(spacing: DesignTokens.Space.xs) {
          Spacer(minLength: 0)
          Button("키 지우기") {}.buttonStyle(.app(.destructive, size: .medium, density: Self.pointer))
          Button("연결 확인") {}.buttonStyle(.app(.secondary, size: .medium, density: Self.pointer))
          Button("저장") {}.buttonStyle(.app(.primary, size: .medium, density: Self.pointer))
        }
      }
    }
  }
}

// MARK: - 맥 보드

/// 맥 보드의 부품 견본(사이드바 쪽): 진행 링 다섯 상태와 사이드바 진행 상자.
/// 링은 플랫폼을 가리지 않아 어느 기기에서 열어도 같다. 진행 상자는 맥 보드의 상자(`macBox`)라 맥에서만 그린다.
private struct MacBoardSection: View {
  private static let rings: [(progress: DayProgress?, done: Int, name: String)] = [
    (nil, 0, "없음"),
    (DayProgress(total: 7, segments: []), 0, "0 / 7"),
    (DayProgress(total: 7, segments: [.init(colorHex: "#56CCF2", done: 2)]), 2, "2 / 7"),
    (DayProgress(total: 7, segments: [.init(colorHex: "#56CCF2", done: 4), .init(colorHex: "#6FCF97", done: 2)]), 6, "6 / 7"),
    (DayProgress(total: 7, segments: [.init(colorHex: "#56CCF2", done: 4), .init(colorHex: "#6FCF97", done: 3)]), 7, "7 / 7"),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        GalleryCaption("링 진행 · 지름 56, 선 5, surface 위 (없음 / 0 / 2 / 6 / 모두)")
        SurfaceCard(.surface) {
          HStack(spacing: DesignTokens.Space.md) {
            ForEach(Array(Self.rings.enumerated()), id: \.offset) { _, sample in
              VStack(spacing: DesignTokens.Space.xxs) {
                ZStack {
                  DayProgressRing(
                    progress: sample.progress, lineWidth: 5, background: DesignTokens.Palette.Hex.surface)
                  Text("\(sample.done)")
                    .font(DesignTokens.Typography.heading)
                    .monospacedDigit()
                    .foregroundStyle(DesignTokens.Palette.textPrimary)
                }
                .frame(width: 56, height: 56)
                Text(sample.name)
                  .font(DesignTokens.Typography.micro)
                  .foregroundStyle(DesignTokens.Palette.textSecondary)
              }
              .frame(maxWidth: .infinity)
            }
          }
        }
      }
      #if os(macOS)
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          GalleryCaption("사이드바 진행 상자 · 폭 276 (진행 중 / 할 일 없음 / 모두 끝)")
          VStack(spacing: DesignTokens.Space.sm) {
            SidebarProgressBox(
              progress: Self.rings[2].progress, doneCount: 2, totalCount: 7, message: "예시 안내: 5개가 남았어요.")
            SidebarProgressBox(progress: nil, doneCount: 0, totalCount: 0, message: "예시 안내: 오늘은 비었어요.")
            SidebarProgressBox(
              progress: Self.rings[4].progress, doneCount: 7, totalCount: 7, message: "예시 안내: 모두 끝냈어요.")
          }
          .frame(width: MacLayout.sidebarWidth - 2 * DesignTokens.Space.sm)
        }
      #endif
    }
  }
}

// MARK: - 맥 보드 · 읽을거리

/// 읽을거리 칸의 부품 견본: 뉴스 카드의 다섯 상태와 매일메일 카드의 두 갈래 색조. 모두 지어낸 글이고, 단추는 아무것도 하지 않는다.
/// 맥 보드의 상자(`macBox`)라 맥에서만 그린다.
private struct MacReadingSection: View {
  var body: some View {
    #if os(macOS)
      MacReadingSamples()
    #else
      GalleryCaption("맥에서 열면 보입니다. 이 견본은 맥 보드의 상자(macBox)를 쓰므로 맥에서만 그립니다.")
    #endif
  }
}

// MARK: - 맥 보드 · 채용

/// 채용 칸의 부품 견본: 묶음 머리와 공고 줄, 키 없음 안내, 한도 안내와 저장해 둔 목록. 모두 지어낸 글이다.
private struct MacJobsSection: View {
  var body: some View {
    #if os(macOS)
      MacJobsSamples()
    #else
      GalleryCaption("맥에서 열면 보입니다. 이 견본은 맥 보드의 상자(macBox)를 쓰므로 맥에서만 그립니다.")
    #endif
  }
}

#if os(macOS)
  /// 견본이 쓰는 기준 시각(2026-12-02 10:00 KST)과 닫지 않는 주소 열기. 누르는 견본이 브라우저를 띄우지 않게 한다.
  private enum MacSampleClock {
    static let now = Date(timeIntervalSince1970: 1_796_173_200)
    /// `now` 기준 D-9로 읽히는 마감.
    static let closingDate = Date(timeIntervalSince1970: 1_797_000_000)
  }

  private struct MacReadingSamples: View {
    private static let cardHeight: CGFloat = 190
    private static let columns = [
      GridItem(.adaptive(minimum: MacLayout.readingWidth), spacing: DesignTokens.Space.md, alignment: .top)
    ]

    private static let items: [FeedItem] = [
      FeedItem(
        id: "g1", title: "예시 글: 두 줄까지 보이는 긴 제목은 이렇게 줄을 바꿔 그려지고 그 뒤는 말줄임표로 잘립니다",
        url: URL(string: "https://example.com/a")!, score: 128, comments: 34,
        publishedAt: MacSampleClock.now.addingTimeInterval(-3_600)),
      FeedItem(
        id: "g2", title: "예시 글 둘", url: URL(string: "https://example.com/b")!, score: 45, comments: 7,
        publishedAt: MacSampleClock.now.addingTimeInterval(-86_400)),
      FeedItem(
        id: "g3", title: "예시 글 셋", url: URL(string: "https://example.com/c")!,
        publishedAt: MacSampleClock.now.addingTimeInterval(-90_000)),
    ]

    var body: some View {
      VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          GalleryCaption("뉴스 카드 · 폭 320 (받는 중 / 받음 / 새로 못 받음 / 실패 / 빈 목록)")
          LazyVGrid(columns: Self.columns, alignment: .leading, spacing: DesignTokens.Space.md) {
            newsCard(detail: "불러오는 중", refreshDisabled: true) { FeedPlaceholderLines() }
            newsCard(detail: "10분 전") { rows }
            newsCard(detail: "1시간 전") {
              FeedStaleBanner(
                text: FeedCardText.message(for: .staleFailed, empty: "") ?? "", retryName: "해커뉴스 다시 시도", onRetry: {})
              rows
            }
            newsCard(detail: "") {
              FeedCardMessage(
                text: FeedCardText.message(for: .failed, empty: "") ?? "", actionName: "해커뉴스 다시 시도", onAction: {})
            }
            newsCard(detail: "방금") {
              FeedCardMessage(text: FeedCardText.emptyNews, actionName: nil, onAction: {})
            }
          }
        }
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          GalleryCaption("매일메일 카드 · 백엔드 / 프론트엔드 색조 (바탕·테두리·강조 글)")
          LazyVGrid(columns: Self.columns, alignment: .leading, spacing: DesignTokens.Space.md) {
            ForEach(MaeilTrack.allCases, id: \.self) { track in
              maeilCard(track)
            }
          }
        }
      }
      .environment(\.openURL, OpenURLAction { _ in .handled })
    }

    private var rows: some View {
      VStack(spacing: 0) {
        ForEach(Self.items) { item in
          NewsRow(item: item, now: MacSampleClock.now)
        }
      }
    }

    private func newsCard<Content: View>(
      detail: String, refreshDisabled: Bool = false, @ViewBuilder content: () -> Content
    ) -> some View {
      VStack(spacing: 0) {
        FeedCardHeader(name: FeedCardText.name(.hackerNews), detail: detail) {
          IconButton(systemName: "arrow.clockwise", accessibilityLabel: "해커뉴스 새로 고침") {}
            .disabled(refreshDisabled)
          FeedLinkButton(title: "열기", symbol: "arrow.up.right", accessibilityName: "해커뉴스 열기") {}
        }
        content()
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .macBox()
      .frame(width: MacLayout.readingWidth, height: Self.cardHeight)
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 매일메일 카드의 접힌 모양(갈래 스위치, 질문, 답 보기·원문 열기). 갈래마다 바탕·테두리·강조색이 다르다.
    private func maeilCard(_ track: MaeilTrack) -> some View {
      let tint = MaeilTint(track)
      return VStack(spacing: 0) {
        FeedCardHeader(name: FeedCardText.maeilName, detail: "10분 전") {
          FeedSegmentedSwitch(options: MaeilTrack.allCases, selection: track, title: \.label) { _ in }
        }
        VStack(alignment: .leading, spacing: 0) {
          Text(FeedCardText.maeilKicker(track))
            .font(DesignTokens.Typography.micro)
            .foregroundStyle(tint.accent)
            .padding(.horizontal, DesignTokens.Space.sm)
          Text("예시 질문: 이 갈래의 오늘의 질문은 이렇게 큰 글자로 놓입니다")
            .font(DesignTokens.Typography.leadStrong)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
            .lineLimit(4)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, DesignTokens.Space.sm)
            .padding(.top, DesignTokens.Space.xxs)
          Spacer(minLength: 0)
          HStack(spacing: DesignTokens.Space.sm) {
            FeedLinkButton(
              title: FeedCardText.answerToggle(isOpen: false), symbol: "chevron.down", accent: tint.accent,
              accessibilityName: FeedCardText.answerToggle(isOpen: false)
            ) {}
            FeedLinkButton(
              title: FeedCardText.openSource, symbol: "arrow.up.right", accent: tint.accent,
              accessibilityName: FeedCardText.openSource
            ) {}
            Spacer(minLength: 0)
            IconButton(systemName: "arrow.clockwise", accessibilityLabel: "매일메일 새로 고침") {}
          }
          .padding(.leading, DesignTokens.Space.sm)
          .padding(.trailing, DesignTokens.Space.xs)
          .padding(.bottom, 2)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .macBox(fill: tint.fill, line: tint.line)
      .frame(width: MacLayout.readingWidth, height: Self.cardHeight)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private struct MacJobsSamples: View {
    private static let postings: [JobPosting] = [
      JobPosting(
        id: "g1", company: "예시기업 하나", title: "예시 백엔드 개발자 채용", jobCode: "예시직무", experience: "신입·경력",
        opensAt: MacSampleClock.now, closing: .date(MacSampleClock.closingDate), url: URL(string: "https://example.com/j1")!),
      JobPosting(
        id: "g2", company: "예시기업 둘", title: "예시 공고 제목", opensAt: MacSampleClock.now, closing: .always,
        url: URL(string: "https://example.com/j2")!),
      JobPosting(
        id: "g3", company: "아주 긴 이름을 가진 예시기업 주식회사 세 번째",
        title: "아주 긴 공고 제목은 두 줄까지만 보이고 그 뒤는 말줄임표로 잘려서 그려집니다 길게 더 길게",
        jobCode: "아주 긴 예시직무 이름", experience: "신입·경력", opensAt: MacSampleClock.now, closing: .onHire,
        url: URL(string: "https://example.com/j3")!),
    ]

    var body: some View {
      VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          GalleryCaption("채용 칸 · 폭 300 (묶음 머리, 공고 줄: 딱지·D-9 / 상시 / 긴 글)")
          box {
            FeedCardHeader(name: JobsColumnText.name, detail: JobsColumnText.subtitle) {
              IconButton(systemName: "arrow.clockwise", accessibilityLabel: "채용공고 새로 고침") {}
            }
            JobGroupHeader(label: "오늘 시작", count: Self.postings.count)
            ForEach(Self.postings) { posting in
              JobRow(posting: posting, now: MacSampleClock.now)
            }
          }
        }
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          GalleryCaption("채용 칸 안내 · 키 없음 (설정 열기) / 한도에 걸렸지만 저장해 둔 목록이 있을 때")
          box(height: 150) {
            FeedCardHeader(name: JobsColumnText.name, detail: JobsColumnText.subtitle) {}
            FeedCardMessage(
              text: JobsColumnText.message(for: .noKey) ?? "", actionName: JobsColumnText.openSettings,
              actionTitle: JobsColumnText.openSettings, onAction: {})
          }
          box {
            FeedCardHeader(name: JobsColumnText.name, detail: JobsColumnText.subtitle) {}
            FeedStaleBanner(text: JobsColumnText.banner(for: .quotaExceeded) ?? "", retryName: nil, onRetry: {})
            JobGroupHeader(label: "어제 시작", count: 1)
            JobRow(posting: Self.postings[1], now: MacSampleClock.now)
          }
        }
      }
      .environment(\.openURL, OpenURLAction { _ in .handled })
    }

    /// 칸의 틀(폭 300, 상자). `height`를 주면 그 높이로 고정한다.
    private func box<Content: View>(height: CGFloat? = nil, @ViewBuilder content: () -> Content) -> some View {
      VStack(spacing: 0) { content() }
        .frame(maxWidth: .infinity, maxHeight: height == nil ? nil : .infinity, alignment: .top)
        .macBox()
        .frame(width: MacLayout.jobsWidth, height: height)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
#endif
#endif
