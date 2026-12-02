#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing
  import ThinkTodoCore

  @testable import ThinkTodo

  /// 관리 모달(카테고리·루틴·설정)이 창 제목과 창 툴바를 건드리지 않는지(설계 8절: 위 막대는 어느 화면에서도 같은 자리다)와 모달의 틀.
  /// 화면의 `navigationTitle`과 `toolbar`는 맥에서 창 제목 막대로 올라가, 제목 막대가 생기면 위 막대가 아래로 밀린다.
  @MainActor
  @Suite struct MacModalSheetTests {
    struct Chrome: Equatable {
      var title: String
      var toolbarItems: Int
    }

    static let windowTitle = "ThinkTodo"

    /// `view`를 제목 있는 창에 올리고 레이아웃이 자리 잡을 때까지 기다린다.
    /// `sceneBridgingOptions`를 켜야 화면의 `navigationTitle`과 `toolbar`가 창으로 올라간다(실제 앱은 `Window`가 같은 일을 한다).
    static func host<V: View>(_ view: V, size: CGSize) -> (window: NSWindow, hosting: NSHostingView<V>) {
      let hosting = NSHostingView(rootView: view)
      hosting.sceneBridgingOptions = [.title, .toolbars]
      hosting.frame = NSRect(origin: .zero, size: size)
      let window = NSWindow(
        contentRect: hosting.frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
      window.title = windowTitle
      window.contentView = hosting
      window.setContentSize(size)
      hosting.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
      hosting.layoutSubtreeIfNeeded()
      return (window, hosting)
    }

    /// SwiftUI가 창에 단 제목과 툴바 항목 수.
    static func chrome<V: View>(of view: V) -> Chrome {
      let (window, _) = host(view, size: CGSize(width: 900, height: 600))
      let result = Chrome(title: window.title, toolbarItems: window.toolbar?.items.count ?? 0)
      window.contentView = nil
      return result
    }

    /// 뷰 트리의 모든 `NSScrollView`(목록)의 프레임을 `hosting` 좌표로.
    static func scrollFrames(in root: NSView) -> [CGRect] {
      var frames: [CGRect] = []
      func visit(_ view: NSView) {
        if view is NSScrollView { frames.append(root.convert(view.bounds, from: view)) }
        view.subviews.forEach(visit)
      }
      visit(root)
      return frames
    }

    private func makeScreens() throws -> AppScreens {
      let environment = try AppEnvironment(mode: .test)
      let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))
      return AppScreens(environment: environment, scheduler: scheduler, now: { CalendarDate(year: 2026, month: 12, day: 1) })
    }

    /// 아무것도 올리지 않는 화면의 창 모양. 아래 검사는 이것과 같아야 한다.
    private var baseline: Chrome { Self.chrome(of: NavigationStack { Text(verbatim: "본문") }) }

    /// 양성 대조군: 이 탐침이 제목과 툴바 항목을 실제로 읽는다. 이게 깨지면 아래 "그대로다" 검사는 아무것도 증명하지 못한다.
    @Test func probeSeesATitleAndAToolbarItem() {
      let seen = Self.chrome(
        of: NavigationStack {
          Text(verbatim: "본문").navigationTitle("제목").toolbar {
            ToolbarItem(placement: .primaryAction) { Button("추가") {} }
          }
        })
      #expect(seen.title == "제목")
      #expect(seen.toolbarItems > 0)
    }

    @Test func plainScreenKeepsTheWindowTitle() {
      #expect(baseline == Chrome(title: Self.windowTitle, toolbarItems: baseline.toolbarItems))
    }

    @Test func categoryListLeavesTheWindowAlone() throws {
      let screens = try makeScreens()
      let seen = Self.chrome(of: NavigationStack { CategoryListView(model: screens.manage) })
      #expect(seen == baseline)
    }

    @Test func routineListLeavesTheWindowAlone() throws {
      let screens = try makeScreens()
      let seen = Self.chrome(of: NavigationStack { RoutineListView(model: screens.manage) })
      #expect(seen == baseline)
    }

    @Test func settingsLeavesTheWindowAlone() throws {
      let screens = try makeScreens()
      let seen = Self.chrome(of: NavigationStack { SettingsView(model: screens.settings) })
      #expect(seen == baseline)
    }

    /// 목록 화면이 모달 폭을 다 쓰고(카테고리 480, 루틴 520), 48 높이의 머리 아래에서 시작한다.
    @Test func listsFillTheModalWidthBelowTheHeader() throws {
      let screens = try makeScreens()
      for modal in [MacModal.categories, MacModal.routines] {
        let size = CGSize(width: modal.width, height: MacModal.height)
        let hosted = Self.host(MacModalSheet(modal: modal, screens: screens, onClose: {}), size: size)
        let frame = try #require(Self.scrollFrames(in: hosted.hosting).first)
        #expect(abs(frame.width - modal.width) < 1)
        #expect(frame.minY >= MacModal.headerHeight - 1)
        #expect(frame.maxY <= MacModal.height + 1)
        hosted.window.contentView = nil
      }
    }

    /// 모달의 틀은 종류마다 정해진 폭×520이다(카테고리 480, 루틴 520, 설정 560).
    @Test func modalSheetsHaveTheirDesignedSize() throws {
      let screens = try makeScreens()
      for modal in [MacModal.categories, .routines, .settings(focus: nil)] {
        let hosted = Self.host(
          MacModalSheet(modal: modal, screens: screens, onClose: {}),
          size: CGSize(width: modal.width, height: MacModal.height))
        let fitting = hosted.hosting.fittingSize
        #expect(abs(fitting.width - modal.width) < 1)
        #expect(abs(fitting.height - MacModal.height) < 1)
        hosted.window.contentView = nil
      }
    }

    /// 모달 틀까지 씌워도 같다(추가 단추와 ×가 창 툴바가 아니라 모달 머리 안에 있다).
    @Test func modalsLeaveTheWindowAlone() throws {
      let screens = try makeScreens()
      let reference = baseline
      for modal in [MacModal.categories, .routines, .settings(focus: nil), .settings(focus: .jobs)] {
        let seen = Self.chrome(of: MacModalSheet(modal: modal, screens: screens, onClose: {}))
        #expect(seen == reference)
      }
    }

    /// 편집 화면(머리 포함)도 창 제목과 툴바를 건드리지 않는다.
    @Test func editScreensLeaveTheWindowAlone() throws {
      let screens = try makeScreens()
      let reference = baseline
      let category = Self.chrome(
        of: CategoryEditView(model: screens.manage, category: screens.manage.newCategoryDraft(), onClose: {}))
      let routine = Self.chrome(
        of: RoutineEditView(model: screens.manage, routine: screens.manage.newRoutineDraft(), onClose: {}))
      #expect(category == reference)
      #expect(routine == reference)
    }
  }
#endif
