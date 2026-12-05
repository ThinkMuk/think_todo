import SwiftUI

/// 설정 화면: 서버 주소와 키, 동기화 상태. 서버 주소나 키를 비워 두면 서버 없이 이 기기에서만 쓴다.
struct SettingsView: View {
  @Bindable var model: SettingsViewModel

  #if os(macOS)
    /// 열 때 곧장 가 있을 자리(채용 칸의 "설정 열기"). 없으면 맨 위에서 시작하고 포커스는 어디에도 가지 않는다.
    var focus: SettingsSection?
    /// 채용공고(사람인) 키 입력칸의 포커스. `focus`가 `.jobs`일 때 열린 뒤에 준다.
    @FocusState private var jobsKeyFocused: Bool
  #endif

  var body: some View {
    scroller
    #if os(macOS)
      .jobsFocusRequest(focus, focused: $jobsKeyFocused)
    #endif
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    // 제목은 위 머리글에 크게 있다. iOS 막대에는 비워 두고(관리 화면과 같다), 맥은 창 제목을 바꾸지 않는다(보드와 같다).
    #if os(iOS)
      .navigationTitle("설정")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .principal) { Text(verbatim: "") } }
    #endif
    // 머리가 스크롤 내용 안에 있어, 막대를 투명하게 두면 올라가는 "설정" 글자가 상태 막대 뒤로 비친다. 막대 바탕을 canvas로 채운다.
    .canvasNavigationBar()
    .task { await model.refresh() }
    // 동기화가 끝날 때마다 올리지 못한 변경 수를 다시 읽는다.
    .onChange(of: model.scheduler.finishedRuns) { Task { await model.refresh() } }
    .settingsErrorAlert(model)
  }

  /// 스크롤 틀. iOS는 빈 곳을 누르면 키보드가 내려가는 틀(`KeyboardDismissScrollView`)이고, 맥은 기본 `ScrollView`다.
  @ViewBuilder
  private var scroller: some View {
    #if os(iOS)
      KeyboardDismissScrollView { content }
    #else
      ScrollView { content }
    #endif
  }

  private var content: some View {
    VStack(spacing: 0) {
      #if os(iOS)
        // 관리 화면과 같은 큰 제목 머리. 스크롤 내용의 맨 위에 있어 키보드가 올라와도 자리를 차지하지 않는다.
        LargeTitleHeader("설정")
      #endif
      // 맥에서는 칸이 넓어도 카드가 너무 퍼지지 않게 폭을 제한하고 가운데에 둔다.
      VStack(alignment: .leading, spacing: DesignTokens.Space.lg) {
        serverSection
        #if os(macOS)
          SaraminSettingsSection(model: model.saramin, focus: $jobsKeyFocused)
            .id(SettingsSection.jobs)
        #endif
        if model.hasServer {
          syncSection
        }
        NotificationSettingsSection(model: model.notifications)
        // 버전은 맨 아래에 작게 둔다. 값을 읽지 못하면 줄 자체를 두지 않는다.
        if let version = AppVersion.current {
          Text(version)
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(DesignTokens.Palette.textMuted)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
        }
      }
      #if os(macOS)
        // 맥은 모달 안이라 시트 폭(560)에서 가로 20씩을 뺀 내용 폭(520)을 그대로 쓴다.
        .frame(maxWidth: .infinity)
        .padding(.horizontal, MacModal.sideInset)
        .padding(.top, DesignTokens.Space.md)
        .padding(.bottom, MacModal.sideInset)
      #else
        .frame(maxWidth: ManageListStyle.maxContentWidth)
        .frame(maxWidth: .infinity)
        .padding(DesignTokens.Space.md)
      #endif
    }
  }

  /// 서버 주소·키 입력과 저장·연결 확인·키 지우기 버튼. 아래에 예시와 http 경고 안내가 붙는다.
  private var serverSection: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
      FormCaption("서버")
      SurfaceCard {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
          UnderlineField("서버 주소", text: $model.serverText)
            .autocorrectionDisabled()
            #if os(iOS)
              .textInputAutocapitalization(.never)
              .keyboardType(.URL)
            #endif
            .onSubmit { Task { await model.save() } }
          // 저장된 키는 다시 보이지 않는다. 입력칸은 새 키를 붙여 넣는 자리이고, 저장하면 비워진다.
          UnderlineField(model.hasKey ? "저장된 키가 있어요" : "키", text: $model.keyText, isSecure: true)
            .autocorrectionDisabled()
            #if os(iOS)
              .textInputAutocapitalization(.never)
            #endif
            .onSubmit { Task { await model.save() } }
          #if os(macOS)
            // 맥은 포인터라 버튼을 중간 크기에 내용 폭으로 두고 오른쪽에 모은다. 가장 중요한 저장이 맨 오른쪽이다.
            HStack(spacing: DesignTokens.Space.xs) {
              Spacer(minLength: 0)
              if model.hasKey { clearKeyButton }
              checkConnectionButton
              saveButton
            }
          #else
            saveButton
            checkConnectionButton
            if model.hasKey { clearKeyButton }
          #endif
          if let message = model.connectionMessage {
            Text(message)
              .font(DesignTokens.Typography.caption)
              .foregroundStyle(DesignTokens.Palette.textSecondary)
          }
        }
      }
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        // 주소가 링크로 바뀌어 눌리지 않도록 문자열 그대로 보인다.
        Text(verbatim: "예: http://192.168.0.2:8080. 키는 서버에 정해 둔 값을 붙여 넣습니다. 둘 중 하나라도 비우면 서버 없이 이 기기에서만 씁니다.")
          .foregroundStyle(DesignTokens.Palette.textSecondary)
        // 저장은 막지 않는다. 같은 집이나 사무실 밖으로 나가는 http 주소면 키가 암호화 없이 오간다.
        if model.showsPlaintextWarning {
          Text(verbatim: "이 주소는 암호화하지 않은 http라서 키가 네트워크에 그대로 실려 갑니다. 같은 기기나 사설망이 아니라면 https 주소를 쓰세요.")
            .foregroundStyle(DesignTokens.Palette.highlight)
        }
      }
      .font(DesignTokens.Typography.caption)
      .padding(.horizontal, DesignTokens.Space.xs)
    }
  }

  /// 올리지 못한 변경 수, 마지막 동기화 시각, 지금 동기화. 서버가 있을 때만 보인다.
  private var syncSection: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
      FormCaption("동기화")
      SurfaceCard {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
          valueRow("아직 올리지 못한 변경", value: model.unsyncedCount.map { "\($0)개" } ?? "—")
          Hairline()
          valueRow("마지막 동기화", value: model.lastSyncedText)
          #if os(macOS)
            HStack(spacing: 0) {
              Spacer(minLength: 0)
              syncNowButton
            }
          #else
            syncNowButton
          #endif
        }
      }
      if model.keyRejected || model.hasRejectedChanges {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          if model.keyRejected {
            Text("서버가 키를 거절했습니다. 설정의 키가 서버와 같은지 확인하세요.")
          }
          if model.hasRejectedChanges {
            Text("서버가 거절한 변경이 있어 동기화가 멈춰 있습니다.")
          }
        }
        .font(DesignTokens.Typography.caption)
        .foregroundStyle(DesignTokens.Palette.textSecondary)
        .padding(.horizontal, DesignTokens.Space.xs)
      }
    }
  }

  /// 설정 화면의 글자 버튼 모양. iOS는 카드 폭을 채우는 큰 버튼, 맥은 포인터라 중간 크기에 내용 폭이다.
  private func actionStyle(_ kind: AppButtonStyle.Kind) -> AppButtonStyle {
    #if os(macOS)
      .app(kind, size: .medium)
    #else
      .app(kind, fullWidth: true)
    #endif
  }

  private var saveButton: some View {
    Button("저장") { Task { await model.save() } }
      .buttonStyle(actionStyle(.primary))
      .disabled(!model.hasUnsavedEdits || model.isSaving)
  }

  /// 저장된 값을 확인한다. 입력 중인 값이 있으면 먼저 저장해야 그 값으로 확인한다.
  private var checkConnectionButton: some View {
    Button("연결 확인") { Task { await model.checkConnection() } }
      .buttonStyle(actionStyle(.secondary))
      .disabled(!model.hasServer || model.hasUnsavedEdits || model.isSaving || model.isCheckingConnection)
  }

  private var clearKeyButton: some View {
    Button("키 지우기", role: .destructive) { Task { await model.clearKey() } }
      .buttonStyle(actionStyle(.destructive))
      .disabled(model.isSaving)
  }

  private var syncNowButton: some View {
    Button("지금 동기화") { model.syncNow() }
      .buttonStyle(actionStyle(.secondary))
      .disabled(model.isSyncing || !model.canSync)
  }

  /// 왼쪽 이름, 오른쪽 값. 이름과 값을 한 번에 읽는다.
  private func valueRow(_ title: String, value: String) -> some View {
    FormRow(title) {
      Text(value)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textSecondary)
    }
    .accessibilityElement(children: .combine)
  }
}

extension View {
  /// 설정 화면의 오류 알림(서버 주소를 쓸 수 없을 때).
  func settingsErrorAlert(_ model: SettingsViewModel) -> some View {
    alert(
      "문제가 생겼어요",
      isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
    ) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(model.errorMessage ?? "")
    }
  }
}
