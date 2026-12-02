#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing
  import ThinkTodoCore

  @testable import ThinkTodo

  /// 화면을 실제로 그려 PNG로 남긴다(눈으로 보는 확인용). 검사는 파일이 생겼는지만 한다.
  /// `ImageRenderer`는 `List`·스크롤 같은 AppKit 뷰를 못 그려서, 창에 올린 `NSHostingView`를 `cacheDisplay`로 그린다.
  @MainActor
  enum BoardRenderer {
    /// 그림이 모이는 곳. `NSTemporaryDirectory()` 아래다.
    static var outputDirectory: URL {
      URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("mac-board-render")
    }

    /// 앱 루트가 입히는 것(어두운 모양, 틴트, 한국어)을 같게 입힌다.
    /// 주소 열기는 받아 두고 하지 않는다(그리는 동안 누른 링크가 실제 브라우저를 띄우지 않게). 안쪽에서 따로 건 환경이 이긴다(`AXBoard`가 기록한다).
    static func themed<V: View>(_ view: V) -> some View {
      view
        .preferredColorScheme(DesignTokens.colorScheme)
        .tint(DesignTokens.Palette.navTint)
        .environment(\.locale, Locale(identifier: "ko_KR"))
        .environment(\.openURL, OpenURLAction { _ in .handled })
    }

    /// `view`를 `size` 크기 창에 올려 그린 뒤 `name.png`로 쓴다. 동기 함수다: 실행 루프를 직접 돌려 레이아웃과 비동기 읽기를 기다린다.
    static func render<V: View>(_ view: V, size: CGSize, name: String, settle: TimeInterval = 0.5) throws -> URL {
      let hosting = NSHostingView(rootView: themed(view))
      hosting.frame = NSRect(origin: .zero, size: size)
      let window = NSWindow(
        contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
      window.appearance = NSAppearance(named: .darkAqua)
      window.contentView = hosting
      window.setContentSize(size)
      hosting.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: settle))
      hosting.layoutSubtreeIfNeeded()

      guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
        throw RenderError.noBitmap
      }
      hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
      guard let png = bitmap.representation(using: .png, properties: [:]) else { throw RenderError.noPNG }

      try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
      let url = outputDirectory.appendingPathComponent("\(name).png")
      try png.write(to: url)
      window.contentView = nil
      return url
    }

    enum RenderError: Error {
      case noBitmap
      case noPNG
    }

    static func fileSize(_ url: URL) -> Int {
      (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }
  }

  @MainActor
  @Suite struct MacBoardRenderTests {
    @Test func galleryMacBoardSectionIsDrawn() throws {
      let url = try BoardRenderer.render(
        ComponentGallery(section: .macBoard).frame(width: 720, height: 420), size: CGSize(width: 720, height: 420),
        name: "gallery-mac-board")
      #expect(BoardRenderer.fileSize(url) > 0)
    }

    // MARK: 맥 창 전체

    /// 데모 데이터를 넣은 화면 묶음. 오늘은 2026-12-01로 고정한다(밀린 일 2, 루틴 후보 1, 카테고리 3 + 미분류).
    /// 두 줄로 접히는 긴 제목 하나를 더 넣는다.
    private func seededScreens() async throws -> AppScreens {
      let today = CalendarDate(year: 2026, month: 12, day: 1)
      let environment = try AppEnvironment(mode: .test)
      let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))
      let screens = AppScreens(environment: environment, scheduler: scheduler, now: { today })
      try await DemoSeed.seed(service: environment.service, today: today)
      _ = try await environment.service.addTodo(
        title: "정보처리기사 실기 대비 모의고사를 풀고 틀린 문제는 오답 노트에 정리해서 스터디원에게 공유하기", date: today, categoryId: nil)
      await screens.reloadAll()
      return screens
    }

    @Test func macRootIsDrawnAtEachWindowSize() async throws {
      let screens = try await seededScreens()
      for (width, height) in [(1000, 700), (1280, 800), (1440, 900), (1512, 950)] {
        let url = try BoardRenderer.render(
          MacRoot(screens: screens).frame(width: CGFloat(width), height: CGFloat(height)),
          size: CGSize(width: width, height: height), name: "macroot-\(width)", settle: 1.0)
        #expect(BoardRenderer.fileSize(url) > 0)
      }
      // 오늘 칸의 끝(루틴 후보 묶음)까지 보이도록 키를 늘려 한 장 더 뜬다.
      let tall = try BoardRenderer.render(
        MacRoot(screens: screens).frame(width: 1280, height: 1300),
        size: CGSize(width: 1280, height: 1300), name: "macroot-1280-tall", settle: 1.0)
      #expect(BoardRenderer.fileSize(tall) > 0)
    }

    /// 다른 날(모레)을 고른 머리: 날짜 제목, 말이 든 부제, 켜진 "오늘" 단추. 좁은 창에서도 단추가 가려지지 않는지 본다.
    @Test func macRootOnAnotherDayIsDrawn() async throws {
      let screens = try await seededScreens()
      await screens.pick(CalendarDate(year: 2026, month: 12, day: 3))
      for (width, height) in [(1000, 700), (1512, 950)] {
        let url = try BoardRenderer.render(
          MacRoot(screens: screens).frame(width: CGFloat(width), height: CGFloat(height)),
          size: CGSize(width: width, height: height), name: "macroot-\(width)-otherday", settle: 1.0)
        #expect(BoardRenderer.fileSize(url) > 0)
      }
    }

    @Test func macRootWithTodoSelectedIsDrawn() async throws {
      let screens = try await seededScreens()
      let todo = try #require(screens.picked.snapshot.groups.flatMap(\.todos).first { $0.title == "운영체제 복습" })
      let selection = MacSelection(id: todo.id, origin: .day(screens.picked.date))
      for (width, height) in [(1000, 700), (1280, 800), (1440, 900), (1512, 950)] {
        let url = try BoardRenderer.render(
          MacRoot(screens: screens, initialSelection: selection).frame(width: CGFloat(width), height: CGFloat(height)),
          size: CGSize(width: width, height: height), name: "macroot-\(width)-selected", settle: 1.0)
        #expect(BoardRenderer.fileSize(url) > 0)
      }
    }
  }
#endif
