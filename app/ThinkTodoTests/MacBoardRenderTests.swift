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
    /// 갤러리의 맥 보드 섹션 셋(사이드바, 읽을거리, 채용)을 그린다.
    @Test(arguments: [
      (GallerySection.macBoard, 620.0), (GallerySection.macReading, 960.0), (GallerySection.macJobs, 700.0),
    ])
    func galleryMacBoardSectionIsDrawn(section: GallerySection, height: Double) throws {
      let size = CGSize(width: 760, height: height)
      let url = try BoardRenderer.render(
        ComponentGallery(section: section).frame(width: size.width, height: size.height), size: size,
        name: "gallery-\(section.rawValue)")
      #expect(BoardRenderer.fileSize(url) > 0)
    }

    // MARK: 맥 창 전체

    /// 데모 데이터를 넣은 화면 묶음. 오늘은 2026-12-01로 고정한다(밀린 일 2, 루틴 후보 1, 카테고리 3 + 미분류).
    /// 두 줄로 접히는 긴 제목 하나를 더 넣는다.
    /// `feeds`를 주면 그 가져오기로 읽을거리·채용을 받는다(안 주면 요청을 거절한다). `clock`은 카드 글자(`N분 전`)를 고정한다.
    /// 그림은 동기로 그려 `.task`가 돌 틈이 없으니, 카드 내용은 부르는 쪽이 모델을 먼저 새로 받아 둔다.
    private func seededScreens(feeds: FeedDependencies? = nil) async throws -> AppScreens {
      let today = CalendarDate(year: 2026, month: 12, day: 1)
      let environment = try AppEnvironment(mode: .test, feeds: feeds)
      let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))
      let screens = AppScreens(environment: environment, scheduler: scheduler, now: { today }, clock: { feedNow })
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

    // MARK: 읽을거리 카드

    private func drawReading(_ screens: AppScreens, sizes: [(Int, Int)], name: String) throws {
      for (width, height) in sizes {
        let url = try BoardRenderer.render(
          MacRoot(screens: screens).frame(width: CGFloat(width), height: CGFloat(height)),
          size: CGSize(width: width, height: height), name: "\(name)-\(width)", settle: 1.0)
        #expect(BoardRenderer.fileSize(url) > 0)
      }
    }

    private func refreshReading(_ screens: AppScreens) async {
      await screens.feeds.refreshAll(now: feedNow, today: screens.todayDate)
    }

    /// 받는 중: 흐린 줄 세 개(요청을 거절하는 가져오기라 아무것도 오지 않는다. 새로 받기 전이라 상태는 loading이다).
    @Test func readingCardsWhileLoadingAreDrawn() async throws {
      let screens = try await seededScreens()
      try drawReading(screens, sizes: [(1000, 700), (1512, 950)], name: "reading-loading")
    }

    /// 받음: 글 목록과 매일메일 질문. 네 가지 창 폭으로 그려 겹침·잘림을 본다.
    @Test func readingCardsLoadedAreDrawn() async throws {
      let fetcher = FakeFeedFetcher()
      await serveReadingFeeds(fetcher)
      let screens = try await seededScreens(feeds: testFeedDependencies(fetcher: fetcher))
      await refreshReading(screens)
      try drawReading(
        screens, sizes: [(1000, 700), (1280, 800), (1440, 900), (1512, 950)], name: "reading-loaded")
    }

    /// 아주 긴 제목: 글 제목은 두 줄에서, 매일메일 질문은 네 줄에서 잘리고 카드 밖으로 번지지 않아야 한다.
    @Test func readingCardsWithLongTitlesAreDrawn() async throws {
      let long = String(repeating: "아주 길게 이어지는 예시 제목입니다 ", count: 8)
      let fetcher = FakeFeedFetcher()
      await serveReadingFeeds(fetcher)
      await fetcher.reply(HackerNewsFeed.topStoriesURL, data: FeedFixtures.hnTopStories([101, 103]))
      await fetcher.reply(FeedFixtures.hnURL(103), data: FeedFixtures.hnItem(103, title: long))
      await fetcher.reply(MaeilTrack.backend.tocURL, text: "# 예시 목차\n\n- [\(long)](contents/be-1.md)\n")
      await fetcher.reply(MaeilTrack.backend.contentURL(number: 1), text: FeedFixtures.maeilBody("예시 답변 1"))
      let screens = try await seededScreens(feeds: testFeedDependencies(fetcher: fetcher))
      await refreshReading(screens)
      try drawReading(screens, sizes: [(1000, 700), (1512, 950)], name: "reading-long")
    }

    /// 매일메일 프론트엔드 갈래(다른 색조).
    @Test func maeilFrontendTintIsDrawn() async throws {
      let fetcher = FakeFeedFetcher()
      await serveReadingFeeds(fetcher)
      let screens = try await seededScreens(feeds: testFeedDependencies(fetcher: fetcher))
      await refreshReading(screens)
      await screens.feeds.maeil.select(.frontend, today: screens.todayDate, now: feedNow)
      try drawReading(screens, sizes: [(1512, 950)], name: "reading-frontend")
    }

    /// 아무것도 못 받음: 안내와 "다시 시도".
    @Test func readingCardsFailedAreDrawn() async throws {
      let screens = try await seededScreens(feeds: testFeedDependencies(fetcher: FakeFeedFetcher()))
      await refreshReading(screens)
      try drawReading(screens, sizes: [(1000, 700), (1512, 950)], name: "reading-failed")
    }

    /// 받아 둔 목록이 있는데 새로 받기가 실패: 목록 위에 안내 줄과 "다시 시도".
    @Test func readingCardsStaleFailedAreDrawn() async throws {
      let fetcher = FakeFeedFetcher()
      await serveReadingFeeds(fetcher)
      let screens = try await seededScreens(feeds: testFeedDependencies(fetcher: fetcher))
      await refreshReading(screens)
      let offline = URLError(.notConnectedToInternet)
      for url in [HackerNewsFeed.topStoriesURL, GeekNewsFeed.frontPageURL, MaeilTrack.backend.tocURL] {
        await fetcher.fail(url, with: offline)
      }
      await refreshReading(screens)
      try drawReading(screens, sizes: [(1000, 700), (1512, 950)], name: "reading-stale")
    }

    // MARK: 채용 칸

    /// 사람인 키(가짜)를 넣은 보관소로 만든 화면. `key`가 nil이면 키 없는 상태다. 공고는 준비하지 않을 수도 있다.
    private func jobsScreens(
      key: String? = fakeSaraminKey, serve: Bool = true, fetcher: FakeFeedFetcher = FakeFeedFetcher()
    ) async throws -> (screens: AppScreens, fetcher: FakeFeedFetcher) {
      await serveReadingFeeds(fetcher)
      if serve { await serveSaramin(fetcher) }
      let store = InMemoryAPIKeyStore()
      if let key { await store.save(key) }
      let screens = try await seededScreens(feeds: testFeedDependencies(fetcher: fetcher, keyStore: store))
      await refreshReading(screens)
      return (screens, fetcher)
    }

    /// 넓은 창(1440 이상)은 채용 칸이 오른쪽에 선다. 묶음 머리글, 딱지, 마감 글자, 아래 줄을 본다.
    @Test func jobsColumnLoadedIsDrawnInWideWindows() async throws {
      let (screens, _) = try await jobsScreens()
      try drawReading(screens, sizes: [(1440, 900), (1512, 950)], name: "jobs-loaded")
    }

    /// 좁은 창은 곁 칸의 스위치로 채용 쪽을 연다(고른 쪽은 설정 묶음에 남는다). 읽을거리 쪽은 스위치가 얹힌 모습을 본다.
    @Test func asideSwitchIsDrawnForBothSides() async throws {
      let (screens, _) = try await jobsScreens()
      try drawReading(screens, sizes: [(1000, 700), (1280, 800)], name: "aside-reading")
      screens.defaults.set(AsideSide.jobs.rawValue, forKey: AsideSide.storageKey)
      try drawReading(screens, sizes: [(1000, 700), (1280, 800)], name: "aside-jobs")
    }

    /// 키 없음: 안내와 "설정 열기". 자소설닷컴 단추는 그대로 있다. 넓은 창과 좁은 창(채용 쪽)에서 본다.
    @Test func jobsColumnWithoutKeyIsDrawn() async throws {
      let (screens, _) = try await jobsScreens(key: nil)
      try drawReading(screens, sizes: [(1512, 950)], name: "jobs-nokey")
      screens.defaults.set(AsideSide.jobs.rawValue, forKey: AsideSide.storageKey)
      try drawReading(screens, sizes: [(1000, 700)], name: "jobs-nokey-aside")
    }

    /// 키가 맞지 않음(저장해 둔 목록이 있어도 숨긴다), 요청 한도(목록 없이 / 목록과 함께), 빈 목록, 실패, 실패 + 저장해 둔 목록.
    @Test func jobsColumnStatesAreDrawn() async throws {
      // 키 거절: 사람인이 키 오류(코드 1)로 답한다.
      let badFetcher = FakeFeedFetcher()
      await badFetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 1))
      let (bad, _) = try await jobsScreens(serve: false, fetcher: badFetcher)
      #expect(bad.feeds.jobs.status == .badKey)
      try drawReading(bad, sizes: [(1512, 950)], name: "jobs-badkey")

      // 한도 초과, 저장해 둔 목록 없음.
      let quotaFetcher = FakeFeedFetcher()
      await quotaFetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 4))
      let (quota, _) = try await jobsScreens(serve: false, fetcher: quotaFetcher)
      #expect(quota.feeds.jobs.status == .quotaExceeded)
      try drawReading(quota, sizes: [(1512, 950)], name: "jobs-quota")

      // 한도 초과, 저장해 둔 목록 있음: 안내 줄 아래에 목록과 사람인 제공이 그대로.
      let (kept, keptFetcher) = try await jobsScreens()
      await keptFetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 4))
      await kept.feeds.jobs.refresh(now: feedNow)
      #expect(kept.feeds.jobs.status == .quotaExceeded)
      try drawReading(kept, sizes: [(1512, 950)], name: "jobs-quota-kept")
      kept.defaults.set(AsideSide.jobs.rawValue, forKey: AsideSide.storageKey)
      try drawReading(kept, sizes: [(1000, 700)], name: "jobs-quota-kept-aside")

      // 빈 목록.
      let emptyFetcher = FakeFeedFetcher()
      await emptyFetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminBody([]))
      let (empty, _) = try await jobsScreens(serve: false, fetcher: emptyFetcher)
      #expect(empty.feeds.jobs.status == .empty)
      try drawReading(empty, sizes: [(1512, 950)], name: "jobs-empty")

      // 받기 실패(목록 없음).
      let (failed, _) = try await jobsScreens(serve: false)
      #expect(failed.feeds.jobs.status == .failed)
      try drawReading(failed, sizes: [(1512, 950)], name: "jobs-failed")

      // 받기 실패(저장해 둔 목록 있음): 안내 줄과 "다시 시도" 아래에 목록.
      let (stale, staleFetcher) = try await jobsScreens()
      await staleFetcher.fail(SaraminAPI.endpoint, with: URLError(.notConnectedToInternet))
      await stale.feeds.jobs.refresh(now: feedNow)
      #expect(stale.feeds.jobs.status == .staleFailed)
      try drawReading(stale, sizes: [(1512, 950)], name: "jobs-stale")
    }

    /// 아주 긴 회사·제목·딱지: 줄이 카드 밖으로 번지지 않고 두 줄에서 잘려야 한다.
    @Test func jobsColumnWithLongTextIsDrawn() async throws {
      let long = String(repeating: "아주 길게 이어지는 예시 이름입니다 ", count: 6)
      var job = FeedFixtures.saraminJob(1, opens: feedKSTMidnight + 600, jobCode: long, experience: long)
      job["company"] = ["detail": ["name": long, "href": "https://example.com/c/1"]]
      var position = try #require(job["position"] as? [String: Any])
      position["title"] = long
      job["position"] = position
      let fetcher = FakeFeedFetcher()
      await fetcher.reply(
        SaraminAPI.endpoint,
        data: FeedFixtures.saraminBody([job, FeedFixtures.saraminJob(2, opens: feedKSTMidnight + 1200)]))
      let (screens, _) = try await jobsScreens(serve: false, fetcher: fetcher)
      try drawReading(screens, sizes: [(1512, 950)], name: "jobs-long")
      screens.defaults.set(AsideSide.jobs.rawValue, forKey: AsideSide.storageKey)
      try drawReading(screens, sizes: [(1000, 700)], name: "jobs-long-aside")
    }

    /// 설정 화면의 "채용공고" 칸: 키 입력 줄(가려 보임), 지우기·연결 확인·저장, 확인 결과 글. 입력한 값은 가짜 키다.
    @Test func settingsSaraminSectionIsDrawn() async throws {
      let (screens, _) = try await jobsScreens(key: nil)
      screens.settings.saramin.keyText = fakeSaraminKey
      await screens.settings.saramin.check()
      #expect(screens.settings.saramin.message == "연결됐어요")
      let url = try BoardRenderer.render(
        // 모달 틀(520 높이)에서는 스크롤해야 보이므로, 채용공고 칸이 다 보이도록 모달 폭(560)의 설정 화면을 길게 그린다.
        SettingsView(model: screens.settings).frame(width: 560, height: 1100),
        size: CGSize(width: 560, height: 1100), name: "settings-saramin", settle: 1.0)
      #expect(BoardRenderer.fileSize(url) > 0)
    }

    /// 할 일 상세 시트: 날짜 머리와 ×, 제목, 카테고리 줄, 메모, 아래 줄(삭제·미루기·완료). 시트 틀(폭 480, 높이 520까지)로 그린다.
    @Test func detailSheetIsDrawn() async throws {
      let screens = try await seededScreens()
      let todo = try #require(screens.picked.snapshot.groups.flatMap(\.todos).first { $0.title == "운영체제 복습" })
      let selection = MacSelection(id: todo.id, origin: .day(screens.picked.date))
      let url = try BoardRenderer.render(
        MacDetailSheet(screens: screens, selection: selection, onClose: {}),
        size: CGSize(width: TodoDetailView.macSheetWidth, height: TodoDetailView.macSheetMaxHeight),
        name: "detail-sheet", settle: 1.0)
      #expect(BoardRenderer.fileSize(url) > 0)
    }

    /// 메모가 10줄을 넘으면 메모 칸 안에서 스크롤하고 시트는 520을 넘지 않는다.
    @Test func detailSheetWithALongMemoIsDrawn() async throws {
      let screens = try await seededScreens()
      let todo = try #require(screens.picked.snapshot.groups.flatMap(\.todos).first { $0.title == "운영체제 복습" })
      var edited = todo
      edited.memo = (1...16).map { "메모 \($0)줄" }.joined(separator: "\n")
      #expect(await screens.picked.save(from: todo, to: edited))
      let selection = MacSelection(id: todo.id, origin: .day(screens.picked.date))
      let url = try BoardRenderer.render(
        MacDetailSheet(screens: screens, selection: selection, onClose: {}),
        size: CGSize(width: TodoDetailView.macSheetWidth, height: TodoDetailView.macSheetMaxHeight),
        name: "detail-sheet-long-memo", settle: 1.0)
      #expect(BoardRenderer.fileSize(url) > 0)
    }
  }
#endif
