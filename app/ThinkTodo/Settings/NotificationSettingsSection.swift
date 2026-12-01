import SwiftUI

/// 설정 화면의 아침 알림: 켜고 끄기, 시각. 권한이 없으면 안내 한 줄.
struct NotificationSettingsSection: View {
  let model: MorningNotificationModel

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
      FormCaption("알림")
      SurfaceCard {
        VStack(alignment: .leading, spacing: 0) {
          Toggle(
            "아침 알림",
            isOn: Binding(get: { model.isEnabled }, set: { value in Task { await model.setEnabled(value) } })
          )
          .tint(DesignTokens.Palette.brand)
          .formToggleStyle()
          if model.isEnabled {
            Hairline()
            DatePicker("시각", selection: timeBinding, displayedComponents: .hourAndMinute)
              .tint(DesignTokens.Palette.brandBright)
              .formRowStyle()
          }
        }
      }
      Group {
        if model.permissionMissing {
          Text("알림 권한이 꺼져 있습니다. 시스템 설정에서 허용해 주세요.")
        } else {
          Text("정한 시각에 그날 남은 할 일을 알려 줍니다. 앞으로 7일 치까지 미리 예약해 둡니다.")
        }
      }
      .font(DesignTokens.Typography.caption)
      .foregroundStyle(DesignTokens.Palette.textSecondary)
      .padding(.horizontal, DesignTokens.Space.xs)
    }
  }

  private var timeBinding: Binding<Date> {
    Binding(
      // 오늘 날짜의 그 시각. 날짜 없이 만든 값은 아주 옛날(서기 1년)이라 시간대 오프셋이 어긋난다.
      get: { Calendar.current.date(bySettingHour: model.hour, minute: model.minute, second: 0, of: .now) ?? .now },
      set: { date in
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        Task { await model.setTime(hour: parts.hour ?? model.hour, minute: parts.minute ?? model.minute) }
      })
  }
}
