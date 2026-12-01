import SwiftUI

/// 설정 화면: 서버 주소와 키, 동기화 상태. 서버 주소나 키를 비워 두면 서버 없이 이 기기에서만 쓴다.
struct SettingsView: View {
  @Bindable var model: SettingsViewModel

  var body: some View {
    Form {
      Section {
        TextField("서버 주소", text: $model.serverText)
          .autocorrectionDisabled()
          #if os(iOS)
            .textInputAutocapitalization(.never)
            .keyboardType(.URL)
          #endif
          .onSubmit { Task { await model.save() } }
        // 저장된 키는 다시 보이지 않는다. 입력칸은 새 키를 붙여 넣는 자리이고, 저장하면 비워진다.
        SecureField(model.hasKey ? "저장된 키가 있습니다" : "키", text: $model.keyText)
          .autocorrectionDisabled()
          #if os(iOS)
            .textInputAutocapitalization(.never)
          #endif
          .onSubmit { Task { await model.save() } }
        Button("저장") { Task { await model.save() } }
          .disabled(!model.hasUnsavedEdits || model.isSaving)
        if model.hasKey {
          Button("키 지우기", role: .destructive) { Task { await model.clearKey() } }
            .disabled(model.isSaving)
        }
        // 저장된 값을 확인한다. 입력 중인 값이 있으면 먼저 저장해야 그 값으로 확인한다.
        Button("연결 확인") { Task { await model.checkConnection() } }
          .disabled(!model.hasServer || model.hasUnsavedEdits || model.isSaving || model.isCheckingConnection)
        if let message = model.connectionMessage {
          Text(message)
            .foregroundStyle(.secondary)
        }
      } header: {
        Text("서버")
      } footer: {
        VStack(alignment: .leading, spacing: 4) {
          // 주소가 링크로 바뀌어 눌리지 않도록 문자열 그대로 보인다.
          Text(verbatim: "예: http://192.168.0.2:8080. 키는 서버에 정해 둔 값을 붙여 넣습니다. 둘 중 하나라도 비우면 서버 없이 이 기기에서만 씁니다.")
          // 저장은 막지 않는다. 같은 집이나 사무실 밖으로 나가는 http 주소면 키가 암호화 없이 오간다.
          if model.showsPlaintextWarning {
            Text(verbatim: "이 주소는 암호화하지 않은 http라서 키가 네트워크에 그대로 실려 갑니다. 같은 기기나 사설망이 아니라면 https 주소를 쓰세요.")
              .foregroundStyle(DesignTokens.Palette.highlight)
          }
        }
      }

      if model.hasServer {
        Section {
          LabeledContent("올리지 못한 변경", value: model.unsyncedCount.map { "\($0)개" } ?? "—")
          LabeledContent("마지막 동기화", value: model.lastSyncedText)
          Button("지금 동기화") { model.syncNow() }
            .disabled(model.isSyncing || !model.canSync)
        } header: {
          Text("동기화")
        } footer: {
          VStack(alignment: .leading, spacing: 4) {
            if model.keyRejected {
              Text("서버가 키를 거절했습니다. 설정의 키가 서버와 같은지 확인하세요.")
            }
            if model.hasRejectedChanges {
              Text("서버가 받지 않은 변경이 있어 올라가지 않고 있습니다.")
            }
          }
        }
      }

      NotificationSettingsSection(model: model.notifications)
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    .navigationTitle("설정")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .task { await model.refresh() }
    // 동기화가 끝날 때마다 올리지 못한 변경 수를 다시 읽는다.
    .onChange(of: model.scheduler.finishedRuns) { Task { await model.refresh() } }
    .settingsErrorAlert(model)
  }
}

extension View {
  /// 설정 화면의 오류 알림(서버 주소를 쓸 수 없을 때).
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
