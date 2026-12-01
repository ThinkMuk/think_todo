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
    static func themed<V: View>(_ view: V) -> some View {
      view
        .preferredColorScheme(DesignTokens.colorScheme)
        .tint(DesignTokens.Palette.navTint)
        .environment(\.locale, Locale(identifier: "ko_KR"))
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

    @Test func fillingCircleStatesAreDrawn() throws {
      let states: [(String, Int, Int)] = [("0-0", 0, 0), ("0-7", 0, 7), ("2-7", 2, 7), ("6-7", 6, 7), ("7-7", 7, 7)]
      for (name, done, total) in states {
        let view = FillingCircle(done: done, total: total)
          .padding(DesignTokens.Space.md)
          .background(DesignTokens.Palette.canvas)
        let url = try BoardRenderer.render(
          view, size: CGSize(width: 96, height: 96), name: "circle-\(name)", settle: 0.2)
        #expect(BoardRenderer.fileSize(url) > 0)
      }
    }
  }
#endif
