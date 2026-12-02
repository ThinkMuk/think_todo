import Testing

@testable import ThinkTodo

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

@Suite struct ComponentGalleryTests {
  // 갤러리는 DEBUG 빌드에만 있어서 갤러리를 쓰는 테스트도 DEBUG에서만 컴파일한다.
  #if DEBUG
    // MARK: 실행 인자 해석

    @Test func noGalleryFlagMeansNoRequest() {
      #expect(ComponentGallery.requested(in: []) == nil)
      #expect(ComponentGallery.requested(in: ["ThinkTodo", "-AppleLanguages", "(ko)"]) == nil)
      // 섹션 이름만 있고 플래그가 없으면 갤러리를 띄우지 않는다.
      #expect(ComponentGallery.requested(in: ["ThinkTodo", "calendar"]) == nil)
    }

    @Test func galleryFlagAloneMeansEverything() {
      #expect(ComponentGallery.requested(in: ["ThinkTodo", "-gallery"]) == .all)
    }

    @Test func galleryFlagWithSectionNameMeansThatSection() {
      #expect(ComponentGallery.requested(in: ["ThinkTodo", "-gallery", "calendar"]) == .section(.calendar))
      #expect(ComponentGallery.requested(in: ["-gallery", "colorsSurfaces"]) == .section(.colorsSurfaces))
      // 맥 포인터 섹션의 이름은 공백 없는 rawValue다("맥 포인터"는 제목일 뿐이다).
      #expect(ComponentGallery.requested(in: ["-gallery", "macPointer"]) == .section(.macPointer))
      #expect(GallerySection.macPointer.title == "맥 포인터")
      #expect(ComponentGallery.requested(in: ["-gallery", "briefing"]) == .section(.briefing))
      #expect(GallerySection.briefing.title == "오늘 브리핑")
    }

    @Test func everySectionNameIsParsed() {
      for section in GallerySection.allCases {
        #expect(ComponentGallery.requested(in: ["-gallery", section.rawValue]) == .section(section))
      }
    }

    @Test func unknownOrFlagLikeNameFallsBackToEverything() {
      #expect(ComponentGallery.requested(in: ["ThinkTodo", "-gallery", "nonexistent"]) == .all)
      #expect(ComponentGallery.requested(in: ["ThinkTodo", "-gallery", "-AppleLanguages", "(ko)"]) == .all)
    }

    @Test func macBoardSectionsAreNamedAndParsed() {
      #expect(ComponentGallery.requested(in: ["-gallery", "macBoard"]) == .section(.macBoard))
      #expect(GallerySection.macBoard.title == "맥 보드")
      #expect(ComponentGallery.requested(in: ["-gallery", "macReading"]) == .section(.macReading))
      #expect(GallerySection.macReading.title == "맥 보드 · 읽을거리")
      #expect(ComponentGallery.requested(in: ["-gallery", "macJobs"]) == .section(.macJobs))
      #expect(GallerySection.macJobs.title == "맥 보드 · 채용")
    }

    @Test func requestExposesItsSection() {
      #expect(GalleryRequest.all.section == nil)
      #expect(GalleryRequest.section(.type).section == .type)
    }

    @Test func sectionRawValuesAreUniqueAndTitled() {
      let names = GallerySection.allCases.map(\.rawValue)
      #expect(Set(names).count == names.count)
      for section in GallerySection.allCases {
        #expect(!section.title.isEmpty)
      }
    }
  #endif

  // MARK: 아이콘 동작

  @Test(arguments: AppAction.allCases)
  func actionFieldsAreNotEmpty(_ action: AppAction) {
    #expect(!action.symbolName.isEmpty)
    #expect(!action.title.isEmpty)
    #expect(!action.accessibilityLabel.isEmpty)
  }

  /// 글자를 보이는 동작은 편집·완료·미루기뿐이다. 나머지는 아이콘만 보인다.
  @Test func onlyThreeActionsShowTitle() {
    let titled = AppAction.allCases.filter(\.showsTitle)
    #expect(titled == [.reorder, .reorderDone, .postponePick])
    #expect(titled.map(\.title) == ["편집", "완료", "미루기"])
  }

  /// 지난 날짜 할 일을 오늘로 옮기는 동작은 아이콘만 보인다(글자는 편집·완료·미루기뿐).
  @Test func postponeTodayIsIconOnly() {
    let action = AppAction.postponeToday
    #expect(action.symbolName == "arrow.uturn.down")
    #expect(action.title == "오늘로")
    #expect(action.accessibilityLabel == "오늘로 옮기기")
    #expect(!action.showsTitle)
  }

  // MARK: 입력

  /// 가린 입력은 `isSecure`를 줄 때만 켜진다(설정의 키 입력이 평문으로 보이지 않게).
  @Test func underlineFieldIsPlainUnlessSecure() {
    #expect(UnderlineField("제목", text: .constant("")).isSecure == false)
    #expect(UnderlineField("키", text: .constant(""), isSecure: true).isSecure)
  }

  // MARK: SF Symbol

  /// 이 플랫폼에 그 이름의 심벌이 있는가. 이름 오타로 빈 아이콘이 나오는 것을 막는다.
  private func symbolExists(_ name: String) -> Bool {
    #if os(macOS)
      NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    #else
      UIImage(systemName: name) != nil
    #endif
  }

  @Test(arguments: AppAction.allCases)
  func actionSymbolsExist(_ action: AppAction) {
    #expect(symbolExists(action.symbolName), "\(action.symbolName)")
  }

  @Test(arguments: ["checklist", "calendar", "folder", "gearshape", "note.text", "repeat", "checkmark", "arrow.right"])
  func componentSymbolsExist(_ name: String) {
    #expect(symbolExists(name), "\(name)")
  }
}
