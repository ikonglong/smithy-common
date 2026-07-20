# smithy-common

`smithy-common` 是 `common` 命名空间下可复用的 Smithy 模型包。它定义公共 HTTP 契约、错误响应、分页参数和基础数据类型，并通过 [JitPack](https://jitpack.io) 以 Maven JAR 分发。

## 适用范围

本包用于在多个 API 模型之间复用稳定的结构和 HTTP 绑定。它不定义具体业务资源、认证方案、授权策略或服务端的幂等存储实现；这些内容由使用本包的服务定义和实现。

所有公共 shape 均位于 `common` 命名空间。消费方可通过 `use common#ShapeName` 引用它们，并在输入或输出结构中组合相应的 mixin。

## 公共模型

| 类别 | Shape | 用途 |
| --- | --- | --- |
| 幂等写入 | `IdempotencyHeader` | 为支持安全重试的写操作提供必需的 `Idempotency-Key` 请求首部。 |
| 响应元数据 | `RequestId`、`CommonOutput` | 为 operation output 提供必需的 UUIDv4 `Request-Id` 响应首部。 |
| 错误 | `Error`、`ErrorCode`、`HTTP4xxOutput`、`HTTP5xxOutput`、`OperationErrors` | 统一 JSON 错误体和 4xx/5xx 错误声明。 |
| 分页 | `PagingParams`、`PageMetadata`、`SortOrder` | 基于游标的列表请求参数和响应元数据。 |
| 通用类型 | `I18nText`、`Language`、`LanguageCode`、`JSONSchema`、`Any` | 国际化文本、语言值和通用文档类型。 |

## HTTP 契约建模

### 认证

`Authorization` 是 Smithy [受限 HTTP 首部](https://smithy.io/2.0/spec/http-bindings.html#restricted-http-headers)。本包不将它绑定为 operation input 成员；认证应在 service 或 operation 上使用 Smithy [认证 trait](https://smithy.io/2.0/spec/authentication-traits.html) 建模。例如，使用 HTTP Bearer 认证的服务可以声明：

```smithy
use smithy.api#httpBearerAuth

@httpBearerAuth
service WidgetService {
    version: "2026-01-01"
}
```

也可以使用 `@httpApiKeyAuth` 建模 API key 的首部或查询参数绑定。认证方案、凭证格式和授权策略均由服务模型与实现定义，不属于本包的 input mixin。

### 请求与响应成员

下表描述 mixin 的 HTTP 绑定和适用边界。`@required` 仅在结构混入该 mixin 后生效；它不表示所有 operation 都必须使用该 mixin。

| Mixin / 成员 | HTTP 绑定 | 要求 | 适用范围与责任 |
| --- | --- | --- | --- |
| `IdempotencyHeader.idempotency_key` | `Idempotency-Key` 请求首部 | 必需，最长 255 字符 | 仅用于服务已实现幂等重试语义的写操作。客户端为一个逻辑操作生成 key，并在重试时复用。服务负责在 24 小时保留期内回放相同请求的原始响应，并拒绝同一 key 对应不同请求的情况。 |
| `CommonOutput.request_id` | `Request-Id` 响应首部 | 必需，36 字符小写 UUIDv4 | 标识一次 HTTP 请求尝试。该包只定义响应首部，不定义对应的请求首部或分布式追踪协议。 |

### 组合示例

以下示例定义一个要求认证、支持幂等重试的创建操作输入，以及带统一响应元数据的输出：

```smithy
use common#CommonOutput
use common#IdempotencyHeader

structure CreateWidgetInput with [IdempotencyHeader] {
    @required
    name: String
}

structure CreateWidgetOutput with [CommonOutput] {
    @required
    widget_id: String
}
```

当某个成员并不适用于所有输出时，应创建专用 mixin，而不是加入 `CommonOutput`。认证要求应始终通过 service 或 operation 的认证 trait 表达。

### 错误与分页

`OperationErrors` 将 `HTTP4xxOutput` 和 `HTTP5xxOutput` 附加到 operation。两种错误输出均包含 `Error` JSON payload，并通过 `CommonOutput` 返回 `Request-Id`。

`PagingParams` 为列表 operation 提供 `limit`、`starting_after`、`ending_before` 和 `order` 查询参数；`limit` 的范围为 1 到 100。`PageMetadata` 的 `has_more` 为必需字段，`next_page_cursor` 仅在存在下一页时提供，并可作为下一次请求的 `starting_after` 值。

## 依赖与使用

### Smithy CLI

在消费方的 `smithy-build.json` 中声明 JitPack 仓库和版本依赖：

```jsonc
{
  "maven": {
    "repositories": [
      { "url": "https://repo.maven.apache.org/maven2/" },
      { "url": "https://jitpack.io" }
    ],
    "dependencies": [
      "com.github.ikonglong:smithy-common:0.2.1"
    ]
  }
}
```

### Smithy Gradle 插件

在 Gradle 项目中，将模型包加入运行时 classpath：

```kotlin
repositories {
    mavenCentral()
    maven { url = uri("https://jitpack.io") }
}

dependencies {
    implementation("com.github.ikonglong:smithy-common:0.2.1")
}
```

`error.smithy` 使用的 `smithytranslate-traits` 已作为本包的 `api` 依赖发布。消费方无需单独声明该 trait 包。

## 发布版本

当前最新版本为 **`0.2.1`**。本包仍处于 SemVer `0.x` 阶段，消费方应显式升级版本并审阅发布说明。

- `com.github.ikonglong:smithy-common:0.2.1`：推荐的固定版本。
- `com.github.ikonglong:smithy-common:main-SNAPSHOT`：跟随 `main` 的可变开发版本。

JitPack 坐标的版本段与 Git tag 完全一致，tag 不使用 `v` 前缀。Gradle 使用 `main-SNAPSHOT` 时会缓存可变版本；需要立即获取最新构建，可执行：

```bash
./gradlew build --refresh-dependencies
```

### 0.2.1

- 完善公共 HTTP 契约、认证建模、服务责任和 mixin 组合方式的文档。
- 修复独立 Smithy CLI 的 trait 依赖解析，并保留 Gradle 对发布 JAR 的独立校验。

### 0.2.0

- **破坏性变更：**`HTTP4xxResp` 和 `HTTP5xxResp` 分别更名为 `HTTP4xxOutput` 和 `HTTP5xxOutput`；`OperationErrors` 已改为引用新名称。
- 新增 `IdempotencyHeader`，定义 `Idempotency-Key` 请求首部。
- 新增 `RequestId` 和 `CommonOutput`，为输出定义 UUIDv4 `Request-Id` 响应首部。

## 构建与发布

本仓库需要 JDK 17 或更高版本。

```bash
smithy build
./gradlew build
./gradlew publishToMavenLocal
```

`smithy-build.json` 是独立 CLI 的默认配置，并声明构建所需的 Maven trait 依赖。Gradle 使用 `smithy-build.gradle.json`，通过 Gradle 的 `api` 依赖提供同一 trait，并独立校验最终 JAR。不要执行 `smithy build .`：该命令会递归扫描仓库中的非模型文件和 JAR；请直接执行 `smithy build`。

JitPack 在首次请求某个 tag 时执行 `./gradlew build publishToMavenLocal` 并缓存产物，因此发布流程只需推送包含可复现构建的 tag。
