// swift-tools-version: 6.0
import PackageDescription

// ThinkTodoCore는 Foundation·CryptoKit만 쓰는 순수 로직이고, SwiftData는 ThinkTodoPersistence에만 둔다.
// LocalStoreContractTests가 InMemoryStore와 SwiftDataStore 두 구현에 같은 테스트를 돌리므로
// ThinkTodoCoreTests도 ThinkTodoPersistence에 의존한다(테스트 타깃에만 생기는 의존이고 제품 의존 방향은 그대로다).
let package = Package(
  name: "ThinkTodoCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "ThinkTodoCore", targets: ["ThinkTodoCore"]),
    .library(name: "ThinkTodoPersistence", targets: ["ThinkTodoPersistence"]),
  ],
  targets: [
    .target(name: "ThinkTodoCore"),
    .target(name: "ThinkTodoPersistence", dependencies: ["ThinkTodoCore"]),
    .testTarget(name: "ThinkTodoCoreTests", dependencies: ["ThinkTodoCore", "ThinkTodoPersistence"]),
    .testTarget(name: "ThinkTodoPersistenceTests", dependencies: ["ThinkTodoCore", "ThinkTodoPersistence"]),
  ],
  swiftLanguageModes: [.v6]
)
