import SwiftUI

struct RootView: View {
  @State private var model: DayViewModel

  init(environment: AppEnvironment) {
    _model = State(initialValue: DayViewModel(service: environment.service))
  }

  var body: some View {
    DayView(model: model)
  }
}

#Preview {
  // 메모리 저장소라 열기가 실패하지 않는다.
  RootView(environment: try! AppEnvironment(mode: .test))
}
