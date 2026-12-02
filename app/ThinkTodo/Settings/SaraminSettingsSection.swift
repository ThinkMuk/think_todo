#if os(macOS)
  import SwiftUI

  /// 설정 화면의 채용공고(사람인) 키: 입력칸과 지우기·연결 확인·저장 버튼, 아래에 안내 글.
  /// 서버 섹션과 같은 모양이다. 저장된 키는 다시 보이지 않고, 입력칸은 새 키를 붙여 넣는 자리이며 저장하면 비워진다.
  /// 버튼 글자는 서버 섹션과 같아서 보조기술이 구별하도록 이름을 따로 준다.
  struct SaraminSettingsSection: View {
    @Bindable var model: SaraminKeyModel
    /// 쓰는 쪽이 키 입력칸의 포커스를 정한다(채용 칸의 "설정 열기"가 이 칸으로 바로 보낸다). 안 주면 칸이 스스로 갖는다.
    var focus: FocusState<Bool>.Binding?

    var body: some View {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
        FormCaption("채용공고")
        SurfaceCard {
          VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            UnderlineField(
              model.hasKey ? "저장된 키가 있어요" : "사람인 키", text: $model.keyText, isSecure: true, focus: focus)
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

  extension View {
    /// 설정을 `focus: .jobs`로 열었으면 채용공고 섹션을 맨 위로 스크롤하고 그 키 입력칸에 포커스를 준다.
    /// 바뀌는 것은 스크롤 위치와 포커스뿐이다(키체인은 읽지도 쓰지도 않는다). 시트가 자리를 잡은 뒤에 포커스를 준다.
    func jobsFocusRequest(_ section: SettingsSection?, focused: FocusState<Bool>.Binding) -> some View {
      modifier(JobsFocusRequest(section: section, focused: focused))
    }
  }

  private struct JobsFocusRequest: ViewModifier {
    let section: SettingsSection?
    let focused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
      ScrollViewReader { proxy in
        content.task(id: section) {
          guard section == .jobs else { return }
          await Task.yield()
          proxy.scrollTo(SettingsSection.jobs, anchor: .top)
          try? await Task.sleep(for: MacEditFocus.sheetDelay)
          // 기다리는 사이 설정이 닫혔으면(취소) 포커스를 주지 않는다.
          guard !Task.isCancelled else { return }
          focused.wrappedValue = true
        }
      }
    }
  }
#endif
