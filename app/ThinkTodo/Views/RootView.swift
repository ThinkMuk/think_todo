import SwiftUI

struct RootView: View {
  @State private var model: DayViewModel
  @State private var month: MonthViewModel
  @State private var manage: ManageViewModel

  init(environment: AppEnvironment) {
    // 로컬 저장소를 바꾸는 쓰기가 성공한 뒤의 신호는 여기 한 곳에서 정한다(A4가 동기화 예약을 연결할 자리).
    // 쓰기를 하는 하루 화면과 관리 화면이 같은 것을 받는다. 달력은 읽기만 해서 받지 않는다.
    let onLocalChange: @MainActor () -> Void = {}
    _model = State(initialValue: DayViewModel(service: environment.service, onLocalChange: onLocalChange))
    _month = State(initialValue: MonthViewModel(service: environment.service))
    _manage = State(initialValue: ManageViewModel(service: environment.service, onLocalChange: onLocalChange))
  }

  var body: some View {
    DayView(model: model, month: month, manage: manage)
  }
}

#Preview {
  // 메모리 저장소라 열기가 실패하지 않는다.
  RootView(environment: try! AppEnvironment(mode: .test))
}
