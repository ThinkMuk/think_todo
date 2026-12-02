#if os(macOS)
  import SwiftUI

  /// 설정 화면의 채용공고(사람인) 키: 입력칸과 지우기·연결 확인·저장 버튼, 아래에 안내 글.
  /// 서버 섹션과 같은 모양이다. 저장된 키는 다시 보이지 않고, 입력칸은 새 키를 붙여 넣는 자리이며 저장하면 비워진다.
  /// 버튼 글자는 서버 섹션과 같아서 보조기술이 구별하도록 이름을 따로 준다.
  struct SaraminSettingsSection: View {
    @Bindable var model: SaraminKeyModel

    var body: some View {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
        FormCaption("채용공고")
        SurfaceCard {
          VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            UnderlineField(model.hasKey ? "저장된 키가 있어요" : "사람인 키", text: $model.keyText, isSecure: true)
              .autocorrectionDisabled()
              .onSubmit { Task { await model.save() } }
            HStack(spacing: DesignTokens.Space.xs) {
              Spacer(minLength: 0)
              if model.hasKey {
                Button("지우기", role: .destructive) { Task { await model.clear() } }
                  .buttonStyle(.app(.destructive, size: .medium))
                  .disabled(model.isSaving)
                  .accessibilityLabel("사람인 키 지우기")
              }
              Button("연결 확인") { Task { await model.check() } }
                .buttonStyle(.app(.secondary, size: .medium))
                .disabled((!model.hasKey && !model.keyTextIsEdited) || model.isSaving || model.isChecking)
                .accessibilityLabel("사람인 키 연결 확인")
              Button("저장") { Task { await model.save() } }
                .buttonStyle(.app(.primary, size: .medium))
                .disabled(!model.keyTextIsEdited || model.isSaving)
                .accessibilityLabel("사람인 키 저장")
            }
            if let message = model.message {
              Text(message)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(DesignTokens.Palette.textSecondary)
            }
          }
        }
        Text("사람인 Open API에서 직접 발급한 키를 넣어요. 키는 이 맥의 키체인에만 저장돼요.")
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .padding(.horizontal, DesignTokens.Space.xs)
      }
      .task { await model.refresh() }
    }
  }
#endif
