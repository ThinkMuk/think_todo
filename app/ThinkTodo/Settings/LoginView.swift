import SwiftUI

/// 아이디와 비밀번호로 로그인한다. 시트 안에서 열리고, 성공하면 닫힌다.
/// 서버가 토큰을 거절해 요청된 경우(루트 시트)와 설정 화면의 "로그인" 버튼에서 같은 화면을 쓴다.
/// 입력한 비밀번호는 이 화면의 `@State`에만 있고, 시도가 끝나면 지운다.
struct LoginView: View {
  let model: SettingsViewModel
  @State private var username = ""
  @State private var password = ""
  @State private var isWorking = false
  @Environment(\.dismiss) private var dismiss

  private var canSubmit: Bool { !username.isEmpty && !password.isEmpty && !isWorking }

  var body: some View {
    Form {
      Section {
        TextField("아이디", text: $username)
          .autocorrectionDisabled()
          #if os(iOS)
            .textInputAutocapitalization(.never)
            .textContentType(.username)
          #endif
        SecureField("비밀번호", text: $password)
          #if os(iOS)
            .textContentType(.password)
          #endif
          .onSubmit { submit() }
      } footer: {
        if model.hasServer {
          Text("\(model.savedServerText)에 로그인합니다.")
        }
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background { DesignTokens.background.ignoresSafeArea() }
    .navigationTitle("로그인")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("취소") { dismiss() }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("로그인") { submit() }
          .disabled(!canSubmit)
      }
    }
    .settingsErrorAlert(model)
  }

  private func submit() {
    guard canSubmit else { return }
    isWorking = true
    Task {
      let succeeded = await model.login(username: username, password: password)
      password = ""
      isWorking = false
      if succeeded { dismiss() }
    }
  }
}
