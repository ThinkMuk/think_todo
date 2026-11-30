import SwiftUI

/// 설정 화면: 서버 주소, 계정, 동기화 상태. 서버 주소를 비워 두면 서버 없이 이 기기에서만 쓴다.
struct SettingsView: View {
  @Bindable var model: SettingsViewModel
  @State private var showingLogin = false

  var body: some View {
    Form {
      Section {
        TextField("서버 주소", text: $model.serverText)
          .autocorrectionDisabled()
          #if os(iOS)
            .textInputAutocapitalization(.never)
            .keyboardType(.URL)
          #endif
          .onSubmit { Task { await model.saveServer() } }
        Button("저장") { Task { await model.saveServer() } }
          .disabled(!model.serverTextIsEdited || model.isSavingServer)
      } header: {
        Text("서버")
      } footer: {
        // 주소가 링크로 바뀌어 눌리지 않도록 문자열 그대로 보인다.
        Text(verbatim: "예: http://192.168.0.2:8080. 비워 두면 서버 없이 이 기기에서만 씁니다.")
      }

      if model.hasServer {
        Section("계정") {
          if model.isLoggedIn {
            Button("로그아웃", role: .destructive) { Task { await model.logout() } }
          } else {
            Text("로그인하지 않았습니다.")
              .foregroundStyle(.secondary)
            Button("로그인") { showingLogin = true }
          }
        }

        Section {
          LabeledContent("올리지 못한 변경", value: model.unsyncedCount.map { "\($0)개" } ?? "—")
          LabeledContent("마지막 동기화", value: model.lastSyncedText)
          Button("지금 동기화") { model.syncNow() }
            .disabled(model.isSyncing || !model.isLoggedIn)
        } header: {
          Text("동기화")
        } footer: {
          if model.hasRejectedChanges {
            Text("서버가 받지 않은 변경이 있어 올라가지 않고 있습니다.")
          }
        }
      }

      NotificationSettingsSection(model: model.notifications)
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background { DesignTokens.background.ignoresSafeArea() }
    .navigationTitle("설정")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .task { await model.refresh() }
    // 동기화가 끝날 때마다 올리지 못한 변경 수를 다시 읽는다.
    .onChange(of: model.scheduler.finishedRuns) { Task { await model.refresh() } }
    .sheet(isPresented: $showingLogin) {
      NavigationStack { LoginView(model: model) }
    }
    .settingsErrorAlert(model)
  }
}

extension View {
  /// 설정 화면의 오류 알림. 로그인 시트 안에서도 떠야 하므로 시트와 설정 화면이 각각 붙인다.
  func settingsErrorAlert(_ model: SettingsViewModel) -> some View {
    alert(
      "확인해 주세요",
      isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
    ) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(model.errorMessage ?? "")
    }
  }
}
