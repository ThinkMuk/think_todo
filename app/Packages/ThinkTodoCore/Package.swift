// swift-tools-version: 6.0
import PackageDescription

// ThinkTodoPersistence(SwiftData 저장소)는 C3에서 추가한다.
// 빈 타깃은 git이 빈 폴더를 추적하지 않아 체크아웃 후 빌드가 깨지기 때문에 지금은 선언하지 않는다.
let package = Package(
  name: "ThinkTodoCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "ThinkTodoCore", targets: ["ThinkTodoCore"])
  ],
  targets: [
    .target(name: "ThinkTodoCore"),
    .testTarget(name: "ThinkTodoCoreTests", dependencies: ["ThinkTodoCore"]),
  ],
  swiftLanguageModes: [.v6]
)
