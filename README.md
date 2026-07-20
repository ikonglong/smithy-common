# smithy-common

可复用的公共 Smithy 模型（`common` 命名空间）：错误结构、分页、国际化与通用类型。
通过 [JitPack](https://jitpack.io) 以 Maven JAR 形式分发，供各 API 定义仓库依赖、复用同一套公共模型。

## 内容

`model/` 下的 `common` 命名空间：

| 文件 | 提供 |
| --- | --- |
| `error.smithy` | `Error`、`ErrorCode`、`HTTP4xxOutput`、`HTTP5xxOutput`、`OperationErrors`（mixin） |
| `pagination.smithy` | `PagingParams` / `PageMetadata`（mixin）、`SortOrder` |
| `types.smithy` | `IdempotencyHeader`、`RequestId`、`CommonOutput`、`I18nText`、`Language`、`LanguageCode`、`JSONSchema`、`Any` |

## 在消费方使用

在消费方的 `smithy-build.json` 中加入依赖与 JitPack 仓库：

```jsonc
{
  "maven": {
    "dependencies": [
      "com.github.ikonglong:smithy-common:0.2.0"
    ],
    "repositories": [
      { "url": "https://repo.maven.apache.org/maven2/" },
      { "url": "https://jitpack.io" }
    ]
  }
}
```

> 日常联调迭代可改用 `main-SNAPSHOT` 始终跟随最新提交，详见[版本](#版本)。

随后即可在模型里直接引用，例如：

```smithy
use common#OperationErrors
use common#PagingParams
use common#Error
```

> `smithytranslate-traits`（`error.smithy` 依赖它）已作为本包的 `api` 依赖，会通过 POM 传递给消费方，消费方无需单独声明。

## 通用 HTTP 契约

### 幂等写入

对显式支持幂等重试的写操作，在输入结构中混入 `IdempotencyHeader`。它将成员绑定为 `Idempotency-Key` 请求首部：客户端为一个逻辑操作生成 key，并在该操作的重试中复用同一个 key。

```smithy
use common#IdempotencyHeader

structure CreateWidgetInput with [IdempotencyHeader] {
    name: String
}
```

不要将该 mixin 用于不支持幂等语义的操作；读取和删除等本身幂等的操作通常也不需要它。

### 响应请求标识

`CommonOutput` 是所有通用 operation output 成员的稳定 mixin 入口。目前它提供必需的 `Request-Id` 响应首部：一个 36 字符、小写 UUIDv4，用于标识单次 HTTP 请求尝试。后续新增真正适用于所有输出的协议级成员时，已使用该 mixin 的输出无需改动。

```smithy
use common#CommonOutput

structure CreateWidgetOutput with [CommonOutput] {
    widget_id: String
}
```

`HTTP4xxOutput` 与 `HTTP5xxOutput` 已混入 `CommonOutput`，因此错误响应同样包含 `Request-Id`。

## 0.2.0 变更

- **破坏性变更：**`HTTP4xxResp`、`HTTP5xxResp` 分别更名为 `HTTP4xxOutput`、`HTTP5xxOutput`；`OperationErrors` 已改为引用新名称。
- 新增 `IdempotencyHeader`，定义必需的 `Idempotency-Key` 请求首部。
- 新增 `RequestId` 与 `CommonOutput`，为输出提供必需的 UUIDv4 `Request-Id` 响应首部，并预留通用输出成员的扩展点。

## 版本

当前最新发布为 **`0.2.0`**，处于 SemVer `0.x` 预发布阶段（允许破坏性变更）：

- `com.github.ikonglong:smithy-common:0.2.0` —— **推荐**，锁定稳定版本，后续 `0.x` 升级时消费方显式更新。
- `com.github.ikonglong:smithy-common:main-SNAPSHOT` —— 始终跟随 `main` 最新提交（**可变**，JitPack 按需重建并有缓存 TTL），适合团队内部开发迭代。

最终稳定后升 `1.0.0` 作为首个正式版。

JitPack 坐标的版本段等于 git tag 字符串原样（tag 不带 `v` 前缀）。

### 拉取最新 `main-SNAPSHOT`

Gradle 会缓存可变版本。需要立即获取 JitPack 上最新的 `main-SNAPSHOT` 时，在消费方项目根目录执行：

```bash
./gradlew build --refresh-dependencies
```

## 构建

```bash
smithy build --config smithy-build-cli.json  # 独立 Smithy CLI；自动解析 smithytranslate-traits
./gradlew build          # 产出 build/libs/smithy-common-*.jar，内含 META-INF/smithy/
./gradlew publishToMavenLocal
```

`smithy-build.json` 服务于 Gradle，并通过 Gradle 的 `api` 依赖提供 trait；`smithy-build-cli.json` 服务于独立 CLI，并声明相同的 Maven 依赖。不要使用 `smithy build .`，因为它会递归扫描仓库中的非模型文件。

JitPack 在消费方首次拉取某版本时，于其 JDK 17 环境执行 `./gradlew build publishToMavenLocal` 现场构建并缓存，本仓库无需自行发布。

需要 JDK 17+。
