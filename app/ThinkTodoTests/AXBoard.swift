#if os(macOS)
  import AppKit
  import SwiftUI
  import ThinkTodoCore

  @testable import ThinkTodo

  /// 접근성 트리의 한 요소(읽은 값의 사진).
  struct AXNode {
    let object: NSObject
    let role: String
    let label: String
    let value: String
    let isSelected: Bool
    /// 이름이 있는 조상들의 이름(바깥에서 안쪽 순서).
    let path: [String]
  }

  /// `openURL` 환경이 받은 주소를 모아 둔다(뷰 안에서 쓰는 클로저가 `AXBoard`의 초기화 도중 `self`를 잡지 않게 따로 둔다).
  @MainActor
  final class OpenedURLs {
    var urls: [URL] = []
  }

  /// 맥 보드(`MacRoot`)를 화면 밖 창에 올려, 보조기술이 보는 접근성 트리를 읽고 누르기(AXPress)를 보낸다.
  /// SwiftUI의 접근성 노드는 `NSAccessibilityProtocol`로 캐스트되지 않아 `NSObject`의 셀렉터로 읽는다.
  /// 접근성 트리는 보조기술이 붙었을 때만 만들어지므로, 쓰는 동안 앱의 접근성 플래그를 켜고 끝나면 되돌린다.
  @MainActor
  final class AXBoard {
    static let today = CalendarDate(year: 2026, month: 12, day: 1)
    private static let flags = ["accessibilityEnabled", "accessibilityEnhancedUserInterface"]
    /// 열린 보드 수와, 처음 열릴 때의 앱 플래그. 보드가 겹쳐 열려도 마지막 보드가 닫힐 때 한 번만 되돌린다.
    private static var openCount = 0
    private static var savedFlags: [String: Bool] = [:]

    let screens: AppScreens
    private let opened: OpenedURLs
    private let window: NSWindow
    private let hosting: NSHostingView<AnyView>

    private init(screens: AppScreens, size: CGSize) {
      self.screens = screens
      let opened = OpenedURLs()
      self.opened = opened
      // 주소 열기는 실제 브라우저를 띄우지 않고 기록만 한다. `themed`의 바깥 환경보다 안쪽이라 이쪽이 이긴다.
      let board = MacRoot(screens: screens)
        .frame(width: size.width, height: size.height)
        .environment(\.openURL, OpenURLAction { url in
          opened.urls.append(url)
          return .handled
        })
      hosting = NSHostingView(rootView: AnyView(BoardRenderer.themed(board)))
      hosting.frame = NSRect(origin: .zero, size: size)
      window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = hosting
      window.isReleasedWhenClosed = false
      window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
    }

    /// 보드가 `openURL`로 연 주소들(누른 순서). 실제로는 열지 않는다.
    var openedURLs: [URL] { opened.urls }

    /// 데모 데이터(오늘 2026-12-01)가 든 보드를 연다. 가로 1512는 읽을거리·채용이 나란히 보이는 넓은 창이다.
    /// `feeds`를 주지 않으면 요청을 거절하는 가져오기를 쓴다(네트워크에 나가지 않는다). 카드 글자(`N분 전`, 마감)가 흔들리지 않게 시계는 `feedNow`로 고정한다.
    static func open(
      size: CGSize = CGSize(width: 1512, height: 950), feeds: FeedDependencies? = nil,
      clock: @escaping @MainActor () -> Date = { feedNow }
    ) async throws -> AXBoard {
      let environment = try AppEnvironment(mode: .test, feeds: feeds)
      let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))
      let screens = AppScreens(environment: environment, scheduler: scheduler, now: { today }, clock: clock)
      try await DemoSeed.seed(service: environment.service, today: today)
      await screens.reloadAll()
      let board = AXBoard(screens: screens, size: size)
      board.start()
      await board.settle()
      return board
    }

    private func start() {
      if Self.openCount == 0 {
        for key in Self.flags where NSApp.responds(to: NSSelectorFromString("set" + key.prefix(1).uppercased() + key.dropFirst() + ":")) {
          Self.savedFlags[key] = NSApp.value(forKey: key) as? Bool ?? false
          NSApp.setValue(true, forKey: key)
        }
      }
      Self.openCount += 1
      window.orderFrontRegardless()
    }

    func close() {
      window.orderOut(nil)
      window.contentView = nil
      Self.openCount -= 1
      if Self.openCount == 0 {
        for (key, value) in Self.savedFlags { NSApp.setValue(value, forKey: key) }
        Self.savedFlags = [:]
      }
    }

    /// 주 실행 줄을 비워 줘야(`await`) 눌러서 만든 `Task`가 돈다. 동기로 `RunLoop`만 돌리면 돌지 않는다.
    func settle(_ seconds: Double = 0.8) async {
      hosting.layoutSubtreeIfNeeded()
      try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
      hosting.layoutSubtreeIfNeeded()
    }

    /// 지금 모습을 `name.png`로 남긴다(눈으로 보는 확인용). 눌러서 바뀐 모습(펼친 답 등)을 그릴 때 쓴다. 놓이는 곳은 `BoardRenderer`와 같다.
    func snapshot(name: String) throws -> URL {
      hosting.layoutSubtreeIfNeeded()
      guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
        throw BoardRenderer.RenderError.noBitmap
      }
      hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
      guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw BoardRenderer.RenderError.noPNG
      }
      try FileManager.default.createDirectory(at: BoardRenderer.outputDirectory, withIntermediateDirectories: true)
      let url = BoardRenderer.outputDirectory.appendingPathComponent("\(name).png")
      try png.write(to: url)
      return url
    }

    // MARK: 읽기

    var nodes: [AXNode] {
      var out: [AXNode] = []
      collect(hosting, path: [], depth: 0, into: &out)
      // 관리 모달은 창에 붙는 시트라 따로 읽는다(시트가 없으면 보드만이다).
      if let sheet = window.attachedSheet?.contentView {
        collect(sheet, path: [], depth: 0, into: &out)
      }
      return out
    }

    /// 창에 시트(관리 모달·빠른 메모)가 떠 있는지.
    var hasSheet: Bool { window.attachedSheet != nil }

    private func collect(_ element: NSObject, path: [String], depth: Int, into out: inout [AXNode]) {
      guard depth < 40 else { return }
      let label = Self.text(element, "accessibilityLabel")
      if depth > 0 {
        out.append(
          AXNode(
            object: element, role: Self.text(element, "accessibilityRole"), label: label,
            value: Self.text(element, "accessibilityValue"), isSelected: Self.isSelected(element), path: path))
      }
      for child in Self.children(of: element) {
        collect(child, path: label.isEmpty ? path : path + [label], depth: depth + 1, into: &out)
      }
    }

    /// 역할, 이름, (이름 있는 조상의 이름 일부)로 찾는다. 같은 것이 여럿이면 트리 순서의 `index`번째.
    func find(role: String? = nil, label: String, under ancestor: String? = nil, index: Int = 0) -> AXNode? {
      let matches = nodes.filter { node in
        (role == nil || node.role == role) && node.label == label
          && (ancestor.map { name in node.path.contains { $0.contains(name) } } ?? true)
      }
      return index < matches.count ? matches[index] : nil
    }

    func contains(role: String? = nil, label: String) -> Bool { find(role: role, label: label) != nil }

    func count(role: String? = nil, label: String) -> Int {
      nodes.filter { (role == nil || $0.role == role) && $0.label == label }.count
    }

    // MARK: 누르기

    /// 보조기술의 누르기(AXPress)와 같은 호출이다. 눌림을 받으면 true, 거절되면 false.
    func press(_ node: AXNode) -> Bool {
      let selector = NSSelectorFromString("accessibilityPerformPress")
      guard node.object.responds(to: selector) else { return false }
      typealias Function = @convention(c) (AnyObject, Selector) -> Bool
      return unsafeBitCast(node.object.method(for: selector), to: Function.self)(node.object, selector)
    }

    // MARK: 셀렉터 읽기

    private static func text(_ element: NSObject, _ name: String) -> String {
      let selector = NSSelectorFromString(name)
      guard element.responds(to: selector), let value = element.perform(selector)?.takeUnretainedValue() else { return "" }
      return "\(value)"
    }

    private static func isSelected(_ element: NSObject) -> Bool {
      let selector = NSSelectorFromString("isAccessibilitySelected")
      guard element.responds(to: selector) else { return false }
      typealias Function = @convention(c) (AnyObject, Selector) -> Bool
      return unsafeBitCast(element.method(for: selector), to: Function.self)(element, selector)
    }

    private static func children(of element: NSObject) -> [NSObject] {
      var list = (element.responds(to: NSSelectorFromString("accessibilityChildren"))
        ? element.perform(NSSelectorFromString("accessibilityChildren"))?.takeUnretainedValue() as? [Any] : nil) ?? []
      let legacy = NSSelectorFromString("accessibilityAttributeValue:")
      if list.isEmpty, element.responds(to: legacy) {
        list = (element.perform(legacy, with: "AXChildren")?.takeUnretainedValue() as? [Any]) ?? []
      }
      return list.compactMap { $0 as? NSObject }
    }
  }
#endif
