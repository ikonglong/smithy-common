# HTTP 请求 ID：命名、语义与设计方案调研

> 调研日期：2026-07-21
>
> 本文讨论通用 API 设计，不以任何现有项目的实现或选择为前提。

## 1. 摘要

请求 ID 看似只是一个字符串，实际同时涉及标识对象、生成方、信任边界、传播方式、日志模型和重试语义。只规定字段名而不规定这些约束，不能形成完整的 API 契约。

主要结论如下：

- 截至调研日期，IANA HTTP Field Name Registry 没有登记通用的 `Request-Id` 或 `X-Request-Id`。两者都是实践中使用的自定义 HTTP 字段，不具有统一的跨厂商语义。IANA 登记的 `Repeatability-Request-ID` 是 OASIS 重复请求协议中的专用字段，不能据此推导出通用请求 ID 标准。
- HTTP 字段名不区分大小写。因此，`Request-Id`、`Request-ID` 和 `request-id` 是同一个字段名；大小写只是文档与代码风格问题。HTTP/2 和 HTTP/3 在线上编码中要求字段名使用小写。
- RFC 6648 不再建议为新定义的参数使用 `X-` 前缀。新 API 可以使用 `Request-Id`；已有代理、框架或兼容性约束也可能使 `X-Request-Id` 更合适。
- 标识一次 HTTP 请求尝试、标识一次可重试的逻辑操作、关联客户端与服务端日志，以及关联跨服务调用链，是四种不同需求，不应默认由同一个 ID 承担。
- Google Cloud General AIPs 定义了一种名称相同但语义不同的字段：[AIP-155](https://google.aip.dev/155) 允许具体 API 方法定义由客户端提供的 `request_id`。其强制契约是：服务端接受该字段后必须保证幂等。因此，它承担幂等键语义，而不是普通日志关联 ID，也不要求在成功响应中回显。
- 将一个请求 ID 原样传播到所有后端服务，能够简化日志搜索，但无法表达扇出、嵌套调用、并发和重试关系。它只能提供粗粒度相关性，不能替代分布式追踪。
- W3C Trace Context 适合跨服务传播因果关系；服务侧生成并在响应中返回的 `Request-Id` 适合标识公共 API 的单次请求尝试，并提供客户支持检索入口。两者可以单独使用，也可以并存。
- W3C Trace Context Level 1 是稳定的 W3C Recommendation；Level 2 截至调研日期仍是 Candidate Recommendation Draft。Level 2 增加了 random Trace ID 标志，但 `traceparent` 中的协议版本仍是 `00`。规范成熟度与线上格式版本是两个不同概念。
- UUIDv4 是通用、简单且不携带业务信息的默认候选。UUIDv7 适合确实需要时间排序或索引局部性的场景，但会暴露大致生成时间。ID 格式应固定，不应只给出宽泛的最大长度。

本文不提供适用于所有系统的唯一答案。选择应从标识对象和故障排查流程出发。若只需作出方案选择，可依次阅读第 2、3、12、13 节；第 7 节是 Trace Context 协议细节，可按需阅读。

## 2. 范围、来源与术语

标识对象、生成方和承载字段是三个独立维度。例如，客户端和服务侧都可以生成“请求尝试 ID”；客户端提供的字段也可能标识一组重试，而不是单次尝试。设计时不应把这些维度混为一类。

### 2.1 标识对象

| 标识对象 | 范围 | 重试时通常如何变化 | 典型用途 |
| --- | --- | --- | --- |
| 请求尝试 | 一次实际发送的 HTTP 请求/响应交换 | 每次尝试使用新值 | 定位访问日志、错误响应和网络请求 |
| 逻辑操作 | 调用方希望完成的一次业务意图，可能包含多次请求尝试 | 同一操作的重试保持不变 | 幂等、工作流、业务审计 |
| Trace ID | 一次跨组件的分布式执行链 | 同一条 trace 内保持不变 | 跨服务追踪和日志关联 |
| Span ID | trace 中一个具体执行单元 | 每个 span 使用新值 | 结合 parent 引用表达调用关系、耗时与单个服务调用 |
| Correlation ID | 一组相关活动；具体范围由系统契约定义 | 由契约决定 | 会话、批次、工作流或粗粒度日志搜索 |

### 2.2 来源与信任属性

| 来源 | 常见角色 | 信任属性 |
| --- | --- | --- |
| 客户端提供 | 在发送前关联客户端日志；也可按特定契约充当幂等键 | 外部输入，不得假定唯一、可信或格式正确 |
| 入口网关生成 | 覆盖入口访问日志和应用日志 | 在网关后的信任域内可作为受控标识 |
| 服务侧生成 | 标识当前服务边界内的一次入站请求尝试 | 服务侧控制格式和生成算法，但随机 ID 仍只有碰撞概率保证 |
| 追踪组件生成 | 生成 Trace ID 和 Span ID | 必须遵循所采用追踪协议的格式、传播和安全规则 |

### 2.3 本文记法

| 写法 | 固定含义 |
| --- | --- |
| 请求 ID、请求标识 | 泛称，不表示某个具体字段或固定生命周期 |
| `Request-Id` | 本文用于示例的自定义 HTTP 字段展示形式 |
| `X-Request-Id` | 另一种常见的自定义 HTTP 字段 |
| AIP-155 `request_id` | 客户端提供、使服务端承担幂等保证的请求消息字段 |
| `RequestInfo.request_id` | 由生成错误详情的服务解释、供诊断使用的字段 |
| `request.id` | 示例中的服务本地结构化日志字段 |
| Trace ID、Span ID | W3C/OpenTelemetry 追踪概念 |

如果一个 ID 被定义为“单次 HTTP 请求尝试的标识”，则客户端重试、重定向后的请求和下游服务调用原则上都应使用新值。用于幂等重放的值需要跨重试保持稳定，因此通用的请求尝试 ID 不应默认与幂等键共享语义。字段名本身没有跨生态的统一含义；Google Cloud [AIP-155](https://google.aip.dev/155) 明确赋予请求消息中的 `request_id` 幂等契约，详见下一节。

## 3. Google Cloud API Design Guide 调研

### 3.1 调研范围与结论

截至 2026-07-21，[General AIPs 目录页](https://google.aip.dev/general)列出 72 篇唯一 AIP，分布在 10 个非空分组。目录与官方仓库的 [`aip/general` 固定源码快照](https://github.com/aip-dev/google.aip.dev/tree/74755fc04ff492149b6e810e3f583507ddd800e0/aip/general)所含 72 个 Markdown 文件完全一致。完整清单见附录 A。

审计结论如下：

| 场景 | 结论 |
| --- | --- |
| 请求侧 | [AIP-155](https://google.aip.dev/155) 允许 API 设计者在请求消息中加入由客户端提供的 `string request_id`；接受该字段后，服务端必须保证幂等 |
| 成功响应侧 | 没有统一的 `request_id` 回显要求，也没有 `response_id` 规范 |
| 错误响应侧 | [AIP-193](https://google.aip.dev/193) 本身不定义请求 ID；它建议使用标准错误详情，其外链 Proto 另定义了服务侧诊断字段 `RequestInfo.request_id` |
| HTTP 字段 | 未定义通用的 `Request-Id`、`X-Request-Id` 或其他请求 ID 字段 |
| 日志与链路追踪 | 未定义通用的 `trace_id`、`correlation_id`、`traceparent` 或 `span_id` 传播方案 |

结论是：AIP-155 允许 API 设计者定义 `request_id`，但并非所有 Google API 都自动接受该字段。只有具体 API 方法定义了它，客户端才能传入；该字段承担幂等契约，不能仅按普通日志关联 ID 实现。

### 3.2 AIP-155：客户端提供的请求标识和幂等契约

[AIP-155: Request identification](https://google.aip.dev/155) 给出的示例字段是：

```proto
// A unique identifier for this request.
// A random UUID is recommended.
string request_id = 4 [
  (google.api.field_info).format = UUID4
];
```

AIP-155 同时列举了并行请求去重、安全重试和审计等用途；其中最重要且具有强制约束的行为是幂等保证。

其规范要求包括：

- API **可以**在请求消息中添加 `request_id`，包括标准方法的请求消息；这不是所有 API 的强制字段。
- 值由客户端提供，必须放在适用的请求消息上，不能放在资源上。
- 字段应当可选。
- API 接受带 `request_id` 的请求后，服务端必须保证幂等。客户端若要让重试被识别为同一请求并获得该保证，需要复用同一个值。
- 检测到重复请求时，服务端应返回先前成功请求的响应；如果历史资源状态已无法还原，可以返回资源的当前状态。
- 服务端可以自行选择记住请求 ID 的合理时间窗口。
- 该字段应能使用 UUID，并可以只允许 UUID。使用 UUID 时必须通过 [AIP-202](https://google.aip.dev/202) 的 `(google.api.field_info).format = UUID4` 标注；示例限制为 36 个 ASCII 字符并推荐随机 UUID。

AIP-155 没有定义以下内容：同一 ID 携带不同请求内容时的行为、唯一性作用域、最短保留期限、过期后的错误、成功响应回显、HTTP 字段名，以及日志或 trace 的传播规则。这些内容若对 API 契约重要，仍需由具体 API 补充。

结合 [AIP-127](https://google.aip.dev/127) 和 [AIP-133](https://google.aip.dev/133) 可以推导其 HTTP/JSON 表现：

- AIP-133 的 Create 方法将资源字段映射到请求体，并要求其余字段映射到查询参数，因此 `request_id` 通常表现为 `?requestId=...`。
- 使用 `body: "*"` 的方法会按 ProtoJSON 映射，将其表现为请求体中的 `requestId`。

这些都是 HTTP transcoding 规则的结果，不表示 AIP-155 定义了 `Request-Id` HTTP 字段。

### 3.3 AIP-193 外链 Proto 中的 `RequestInfo.request_id`

[AIP-193: Errors](https://google.aip.dev/193) 要求错误使用 `google.rpc.Status` 和 `ErrorInfo`，并建议在可行时使用标准错误详情。AIP-193 本身没有定义或直接点名 `RequestInfo.request_id`；它所链接的 [固定版本 `google.rpc.RequestInfo` 定义](https://github.com/googleapis/googleapis/blob/5f933a6c53e57f87e47e3725fceca08cf24b5b16/google/rpc/error_details.proto#L298-L308)包含：

```proto
message RequestInfo {
  string request_id = 1;
  string serving_data = 2;
}
```

该 `request_id` 是“对调用方不透明、仅由生成服务解释的字符串”，例如可用于在服务日志中识别请求。两个同名字段的契约不同：

| 属性 | AIP-155 `request_id` | `RequestInfo.request_id` |
| --- | --- | --- |
| 生成或提供方 | 客户端 | 生成错误详情的服务 |
| 出现位置 | 请求消息 | 错误响应的 `Status.details` |
| 主要用途 | 请求去重；提供后必须保证幂等 | 日志定位、报障和诊断 |
| 重试行为 | 要让重试被识别为同一请求，客户端需要复用 | 未规定；客户端不得假定其跨重试稳定，也不得据此获得幂等保证 |
| 规范强度 | API 可选择支持；支持后必须兑现幂等契约 | AIP-193 没有要求每个错误都返回 `RequestInfo` |
| 成功响应 | 不要求回显 | 没有成功响应侧规范 |

AIP-155、AIP-193 和 `RequestInfo` 的定义均未规定这两个字段相等、互相复制或存在派生关系。服务实现可以自行记录二者的映射，但客户端不能假设它们相同，也不能把响应中的 `RequestInfo.request_id` 用作 AIP-155 重试值。

### 3.4 直接相关和容易混淆的 AIP

- [AIP-148](https://google.aip.dev/148) 只在“Further reading”中指向 AIP-155，不另行定义字段；其 output-only `uid` 标识资源，不标识请求。
- [AIP-133](https://google.aip.dev/133) 从 Create 幂等性角度交叉引用 AIP-155。其 `book_id` / `{resource}_id` 是资源名的末段，不是请求实例 ID。
- [AIP-233](https://google.aip.dev/233)、[AIP-234](https://google.aip.dev/234) 和 [AIP-235](https://google.aip.dev/235) 要求同步批量方法原子执行；异步批量方法通过 `Operation.metadata` 中的 `map<int32, google.rpc.Status> failed_requests` 报告部分失败，键为原请求数组下标。其理由部分拒绝仅为错误关联填充子请求 `request_id`，因为若不能保证单项跨多个批量请求的幂等性，可能与 AIP-155 冲突。
- [AIP-194](https://google.aip.dev/194) 规定哪些调用和错误码适合自动重试，但不定义另一个 ID。
- [AIP-151](https://google.aip.dev/151) 的 `Operation.name` 是服务端分配的异步操作轮询句柄，不是原请求的幂等键。
- [AIP-154](https://google.aip.dev/154) 的 `etag` 标识资源版本；[AIP-158](https://google.aip.dev/158) 的 `page_token` / `next_page_token` 是分页游标。这些字段都不标识一次可重试请求。
- [AIP-193](https://google.aip.dev/193) 的 `ErrorInfo.reason` / `domain` 标识错误类型，而不是请求实例。

### 3.5 覆盖方法

本次审计以 72 篇 AIP 的源 Markdown 正文为准，避免官网侧栏重复列出 AIP-155 造成假命中。检索范围包括 `request_id`、`requestId`、request ID、request identifier 及其 response 对应形式，并补充检索 AIP-155、idempotency、UUID、correlation、trace 和 tracking 等相关语义。

结果如下：

- 字面命中 5 篇：AIP-148、155、233、234、235。
- AIP-133 没有请求 ID 字面命中，但从 Create 幂等性角度引用 AIP-155。
- 72 篇正文中没有 `response_id`、`responseId`、response ID 或 response identifier 规范。
- AIP-193 本身不定义 `RequestInfo.request_id`；该字段来自 AIP-193 所链接的外部标准 Proto。
- 附录 A 按 General 目录的分组和顺序列出全部 72 篇文档；未特别标注的文档正文没有定义或引用请求 ID 或响应 ID 规范。

## 4. HTTP 字段命名与相关标准状态

### 4.1 标准状态与大小写

[RFC 9110 §5.1](https://www.rfc-editor.org/rfc/rfc9110.html#section-5.1) 规定 HTTP 字段名不区分大小写，并建议登记到 IANA HTTP Field Name Registry。[IANA 注册表](https://www.iana.org/assignments/http-fields/http-fields.xhtml)登记了 `Traceparent` 和 `Tracestate`，但截至 2026-07-21 没有登记通用的 `Request-Id` 或 `X-Request-Id`。

因此：

- `Request-Id` 与 `Request-ID` 在协议层没有差异，不能定义为两个不同字段。
- 文档可以选定一种展示形式，但实现必须进行不区分大小写的匹配。
- [RFC 9113 §8.2](https://www.rfc-editor.org/rfc/rfc9113.html#section-8.2) 和 [RFC 9114 §4.2](https://www.rfc-editor.org/rfc/rfc9114.html#section-4.2) 分别要求 HTTP/2 和 HTTP/3 在线上编码中使用小写字段名。因此，抓包中出现 `request-id` 是正常现象。

### 4.2 `Request-Id` 与 `X-Request-Id`

| 名称 | 优势 | 局限 | 适用条件 |
| --- | --- | --- | --- |
| `Request-Id` | 简短；符合 [RFC 6648](https://www.rfc-editor.org/rfc/rfc6648.html) 对新参数不使用 `X-` 前缀的建议；作为新契约较自然 | 不是 IETF 标准字段；可能与现有中间件使用的名称不同 | 新定义且不受既有生态约束的 API |
| `X-Request-Id` | 被 Envoy、反向代理和大量既有系统采用；接入旧基础设施时配置较少 | RFC 6648 不再建议新字段使用 `X-` 前缀；既有字段不因此失效；未来更名会形成双字段兼容负担 | 需要与既有代理、日志或 SDK 契约兼容 |
| `Client-Request-Id` | 明确表示值由客户端提供，减少与服务侧请求尝试 ID 的语义冲突 | 增加一个字段和映射关系；不是统一标准 | 同时保留客户端关联 ID 和服务侧请求尝试 ID |
| `Correlation-Id` | 名称表明它关联一组活动，而非唯一标识一次请求 | 活动集合的边界必须另行定义；不能表达调用树 | 工作流、批次或粗粒度关联 |
| `traceparent` | W3C 标准；携带 Trace ID、父 Span ID 和采样提示；支持跨厂商追踪 | 不是普通请求 ID；值结构和处理规则不可自行修改 | 分布式追踪上下文传播 |

名称不能代替语义定义。即使使用常见的 `X-Request-Id`，仍需说明标识对象、生成方、是否接受外部值、是否传播、响应是否回显，以及重试时是否复用。

### 4.3 不要混淆三类幂等字段

| 字段或规范 | 截至调研日期的状态 | 契约重点 |
| --- | --- | --- |
| AIP-155 `request_id` | 已批准的 Google AIP；是请求消息字段，不是 HTTP 字段 | 具体 API 可选择定义；客户端提供后，服务端必须保证幂等 |
| OASIS `Repeatability-Request-ID` | [IANA 以 provisional 状态登记](https://www.iana.org/assignments/http-fields/http-fields.xhtml)的 HTTP 字段；由 [OASIS Repeatable Requests 1.0](https://docs.oasis-open.org/odata/repeatable-requests/v1.0/cs01/repeatable-requests-v1.0-cs01.html)定义 | 与 `Repeatability-First-Sent` 等字段共同形成完整的重复请求协议，不是通用日志关联 ID |
| `Idempotency-Key` | 截至 2026-07-21，[IETF draft-ietf-httpapi-idempotency-key-header-07](https://datatracker.ietf.org/doc/draft-ietf-httpapi-idempotency-key-header/)已于 2026-04-18 过期，尚无正式 RFC 或 IANA 登记 | 各产品契约可能不同，必须另行规定作用域、保留窗口、请求内容冲突和重放行为 |

这些字段都可能参与安全重试，但不能仅凭名称互换。选用任何字段时，都应以其对应规范和具体 API 契约为准。

## 5. 常见使用方式及其利弊

### 5.1 服务端生成，仅在响应中返回

处理流程：服务端或入口网关在收到请求后生成 ID，将其写入访问日志、应用日志和 `Request-Id` 响应字段。Stripe 的 API 是这种模式的代表：每个 API 请求关联一个标识，并通过响应 `Request-Id` 提供给调用方。

优势：

- 服务端统一控制格式、生成算法和命名空间，可将碰撞概率控制在可接受范围。若契约要求严格唯一，仍需冲突检测或唯一性约束。
- 外部调用方不能通过伪造或重复值污染主要日志索引。
- 客户端无需预先实现 ID 生成逻辑，适合公共 API 和客户支持场景。

局限：

- 客户端只有在收到响应字段后才能得知 ID。DNS、TLS、连接中断或响应字段到达前的故障无法由客户端获得该值。
- 该 ID 本身不能关联请求发出前的客户端日志，除非客户端另有本地 ID。
- 如果下游调用需要使用同一 ID，服务端必须显式传播；传播后又会产生第 5.5 节所述的范围混淆。
- 缓存或幂等重放如果原样重放响应字段，多个请求尝试可能得到同一个 ID，违背“每次尝试唯一”的语义。

适用条件：重点是服务端日志定位、错误响应和客户支持；调用方不需要在收到响应前知道该服务侧请求尝试 ID。

### 5.2 客户端生成，在请求中发送并由响应回显

处理流程：客户端为每次 HTTP 请求尝试生成 ID，通过 `Request-Id` 或类似 HTTP 字段发送；服务端验证后用于日志，并在响应中回显。

这一节讨论的是“单次请求尝试的关联字段”。它不同于 AIP-155：客户端若要让同一请求的重试获得 AIP-155 幂等保证，需要复用 `request_id`，而且 AIP-155 不要求响应回显。

优势：

- 客户端在发送前已经知道 ID，可以把它写入本地日志、网络重试记录和用户侧错误信息。
- 即使客户端没有收到响应，只要请求到达过服务端，运维人员仍可能按客户端提供的 ID 查到服务端记录。
- 请求与响应抓包可以直接通过同一值配对。
- 在不部署完整追踪系统时，可以较低成本关联客户端和第一个服务端。

局限：

- 输入不可信。恶意或错误客户端可以提交重复值、超长值、控制字符或专门制造高基数日志数据。
- 服务端无法假定全局唯一。若直接用作唯一数据库键或日志主键，碰撞会合并不相关请求。
- “服务端回显了 ID”只说明响应使用了该值；没有响应时，客户端仍不能证明服务端已收到请求。
- 如果客户端在重试时复用同一值，它的范围已经覆盖多次请求尝试，不能再作为单次尝试 ID；契约还需明确它究竟是幂等键、逻辑操作 ID 还是 Correlation ID。
- 同一个名称同时表示“客户端提供值”和“服务侧请求尝试 ID”，会使冲突、覆盖和审计规则变得模糊。
- 浏览器跨域行为见第 6.2 节。

适用条件：确实需要在响应前关联客户端与入口服务日志，并且服务端定义了严格的校验、重复值和信任边界策略。

### 5.3 分离客户端关联 ID 与服务侧请求尝试 ID

处理流程：客户端可选发送 `Client-Request-Id`；服务端始终生成自己的 `Request-Id`。日志同时记录两者，响应至少返回服务端 ID，也可以按契约回显客户端 ID。Azure 的部分 API 使用 `x-ms-client-request-id` 和 `x-ms-request-id` 分别表达这两个概念。

优势：

- 生成方和责任边界清晰。客户端值用于关联，服务端值用作内部主查询键。
- 服务端无需让不可信值控制内部主索引，仍可帮助调用方关联其本地日志。
- 可以独立规定两种 ID 的格式、重试行为和保留期限。
- 在入口处记录二者映射后，可同时支持客户排障和内部审计。

局限：

- 每次请求携带并记录两个 ID，SDK、日志查询和支持流程更复杂。
- 如果团队没有统一字段名和查询入口，排障人员容易拿错 ID。
- 映射关系需要在日志生命周期内保留；跨日志平台时可能丢失。

适用条件：公共 API、跨组织调用或不完全信任调用方，同时又需要客户端到服务端的故障关联。

### 5.4 入口网关生成并在系统内传播

处理流程：API 网关、负载均衡器或服务网格入口生成请求 ID，写入入口访问日志，传给应用，并在响应中返回。对外部传入值可以保留、替换或另存。Envoy 默认能够为缺失 ID 的请求生成 UUID，并可配置是否保留外部 `x-request-id`。

优势：

- 在受信任系统的最早入口统一生成，能覆盖网关和应用日志。
- 各业务服务无需重复实现生成、校验和响应注入。
- 可在信任边界替换外部值，降低日志污染和碰撞风险。
- 对使用相同网关栈的服务，接入和运维规则一致。

局限：

- 请求到达网关之前的 CDN、DNS、TLS 或上游代理故障不一定有该 ID。
- 多入口、绕过网关的内部调用或不同网关产品可能产生不一致行为。
- 缓存层位于生成器之前或之后会改变 ID 是标识“客户端尝试”还是“回源请求”。
- 若将入口 ID 原样传播给全部下游，它的实际范围会从单次请求尝试扩展为粗粒度 Correlation ID。

适用条件：存在明确的统一入口，且生成位置、外部值处理和缓存位置都可以被一致控制。

### 5.5 将同一个请求 ID 透传到所有后端服务

处理流程示意：

```text
Client ──R──> Service A
                 ├──R──> Service B
                 ├──R──> Service B  （重试）
                 └──R──> Service C
```

所有服务都在日志中记录 `R`，因此搜索一次即可得到整个调用链的相关日志。

优势：

- 实现成本低，结构化日志和简单文本日志都能通过一次查询关联。
- 不依赖追踪后端、采样策略或完整自动埋点。
- 对线性、同步、调用层级很浅的系统，排障体验直观。
- 适合为旧系统提供过渡性的粗粒度关联能力。

局限：

- **标识范围发生漂移。** 同一个值最初标识一条外部 HTTP 请求，传播后却同时标识多条内部 HTTP/RPC 请求。
- **无法区分扇出和并发。** 上例中的 B、B 重试和 C 都使用 `R`，仅按 ID 不能判断每条日志属于哪次调用。
- **无法表达父子关系。** ID 只能说明“可能相关”，不能还原 A 调用了谁、调用顺序、耗时和关键路径。
- **重试语义模糊。** 下游的多次请求尝试共享 ID 后，无法按 ID 唯一定位一次尝试；改为每次重试生成新值又会断开整链搜索。
- **异步边界模糊。** 消息入队、延迟任务和回调可能远晚于原请求执行，继续传播会让 ID 生命周期无限扩张；停止传播则链路中断。
- **故障域难以界定。** 不同服务若都把该值当作本地唯一键，重复请求、批处理或重新投递可能覆盖记录。
- **缺少追踪控制信息。** 普通请求 ID 不包含 span、采样和厂商状态，无法支持标准追踪协议的完整处理模型。
- **信任风险扩散。** 如果值来自外部客户端，未经清洗地传播会把伪造值和日志注入风险带入整个内部系统。
- **协议和框架兼容性有限。** 每个 HTTP、RPC、消息和任务框架都要手工复制自定义字段，容易在某一跳丢失。

该方案适合作为 Correlation ID 或迁移期的日志搜索键。若系统存在扇出、重试、异步任务或性能分析需求，它不应被当作调用链的唯一数据模型。

### 5.6 每个服务生成自己的本地请求 ID

处理流程：每个服务对自己的入站请求生成本地 ID；跨服务时记录上游 ID 与下游 ID 的映射，或另行传播 Correlation ID。

优势：

- 每个 ID 在语义上只对应一个服务边界内的请求尝试。
- 服务可以独立控制格式、生成算法、保留期限和信任策略。
- 下游不会把外部不可信值当作本地请求主查询键。

局限：

- 仅凭一个 ID 无法搜索整条调用链，必须逐跳查询映射。
- 若自行维护 `parent_request_id`、映射表和传播协议，实际上是在重新实现简化版分布式追踪。
- 映射日志只要丢失一跳，关联链就会断裂。

适用条件：只需要服务内精确定位，或者已经使用标准 Trace Context 负责跨服务关联。

### 5.7 仅使用 W3C Trace Context

处理流程：客户端、代理和服务通过 `traceparent`/`tracestate` 传播追踪上下文；日志记录 `trace_id` 和当前 `span_id`。OpenTelemetry 的日志数据模型支持用这两个字段直接关联日志与 trace。

优势：

- W3C 标准具有跨语言、跨代理和跨可观测性厂商的互操作性。
- `trace-id` 关联整条执行链，span 的父子关系能表达扇出、嵌套调用、并发和重试。
- 可以同时分析调用关系、错误、耗时和关键路径，而不只是执行全文日志搜索。
- OpenTelemetry 等工具可自动把 trace/span 上下文注入日志，减少手工传播代码。

局限：

- 需要埋点、上下文传播以及 trace 和日志后端协同；未埋点的组件会形成断点。
- `sampled` 标志不保证 trace 一定被完整保存。日志即使带有 Trace ID，也可能找不到对应的完整 trace。
- 外部传入的 trace 上下文不可信。攻击者可能伪造 ID 或强制采样，造成数据污染、额外开销和费用。
- 安全边界可能重启 trace；此时客户端 Trace ID 与内部 Trace ID 不再相同，需要额外映射。
- Trace ID 通常属于内部可观测性体系，不一定适合作为长期稳定的公共支持契约。
- 浏览器跨域传播仍受第 6.2 节所述 CORS 规则约束。

如果唯一目标是内部跨服务链路和日志关联，额外的请求侧 `Request-Id` 往往只会重复 Trace Context 的一部分能力。但如果还要求客户端在响应前生成标识、提供公共支持编号或隔离内外追踪 ID，则仍可能需要单独的请求 ID。

### 5.8 W3C Trace Context 与服务侧请求 ID 并存

处理流程：`traceparent` 负责跨服务传播；入口为每次外部 API 请求生成服务侧 `Request-Id` 并在响应中返回。入口日志或根 span 记录二者映射，各服务日志同时记录本地 `request.id`、`trace_id` 和 `span_id`。

优势：

- 单次公共 API 请求、内部执行链和局部 span 各有清晰标识。
- 客户支持可以使用稳定且可公开的请求 ID，而不必暴露内部 trace 标识和拓扑。
- 即使 trace 未采样或已超过追踪保留期，服务端仍可按请求 ID 查询访问日志或审计记录。
- 可以在安全边界重启 trace，同时保留外部请求与内部 trace 的映射。

局限：

- 引入多个 ID，需要统一日志字段、索引、查询入口和支持流程。
- 必须保证映射在入口错误路径、异步处理和多日志平台中不丢失。
- 若团队不理解各自范围，仍可能把请求 ID 错当成 Trace ID。

适用条件：既有公共 API 排障或客户支持需求，又需要准确的内部跨服务追踪。

### 5.9 直接把 Trace ID 当作请求 ID

处理流程：响应 `Request-Id` 直接返回 W3C `trace-id`，或内部所有 `request_id` 字段都存储 Trace ID。

优势：

- 只有一个主要关联值，不需要维护请求 ID 到 Trace ID 的映射。
- W3C Trace ID 固定为 32 个小写十六进制字符，便于校验和跨系统传递。
- 客户提供该值后可以直接查询 trace 和相关日志。

局限：

- Trace ID 标识整个分布式执行链，不保证只对应一条 HTTP 请求；一个 trace 可以包含多个内部请求，甚至多个外部动作。
- `traceparent` 可能由外部调用方生成，不能天然视为服务侧请求主查询键。
- 安全边界重启 trace 后，哪个 Trace ID 应作为响应 ID 会产生歧义。
- API 的公共支持契约会与追踪系统的传播、采样、保留和迁移策略绑定。
- W3C `parent-id` 表示调用方已知的父执行单元，不是接收方即将创建的本地 server span 的 Span ID，因此也不能直接充当接收服务的本地请求 ID。

适用条件：系统明确把该字段定义为“trace identifier”，并能保证一个外部请求与根 trace 的映射关系。若对外仍称其为“单次请求 ID”，语义会在复杂调用链中失真。

## 6. 请求方向、响应方向与信任策略

### 6.1 三种外部值处理策略

| 策略 | 行为 | 优势 | 风险或代价 |
| --- | --- | --- | --- |
| 保留 | 有外部值就沿用，没有时生成 | 客户端和服务端直接使用同一值 | 不可信值控制内部关联键；重复、伪造和日志污染风险最高 |
| 替换 | 在信任边界始终生成新值 | 内部 ID 的格式和来源受控 | 客户端失去原值关联，除非另存映射 |
| 分离 | 保存外部 `Client-Request-Id`，另生成 `Request-Id` | 语义和审计边界清晰 | 多一个字段和映射关系 |

无论采用哪种策略，契约都应回答：

1. 请求字段是可选还是必需？缺失时由谁生成？
2. 非法值是返回 `400`、忽略后生成新值，还是保留为单独的原始字段？
3. 重复出现多个同名字段时如何处理？对单值 ID，拒绝通常比静默拼接更清晰。
4. 响应值是回显客户端值，还是服务侧新生成的请求尝试 ID？
5. 代理可以覆盖该值吗？在哪个信任边界覆盖？
6. 重试、重定向和幂等重放时是否生成新值？
7. 哪些错误响应保证包含 ID？网关拒绝、限流和应用异常是否一致？

### 6.2 浏览器与 CORS

根据 [Fetch Standard](https://fetch.spec.whatwg.org/)：

- `Request-Id`、`X-Request-Id`、`traceparent`、`tracestate` 和 `baggage` 都不属于 CORS-safelisted request-header。跨域浏览器请求携带这些字段时，可能触发 `OPTIONS` 预检；服务端应在 `Access-Control-Allow-Headers` 中显式列出，或仅在不携带凭证且实现允许时使用 `*`。
- `Request-Id` 不属于默认可暴露给 JavaScript 的响应字段。若系统自行在响应中返回 `traceparent` 或 `tracestate`，这些字段同样不会自动暴露。前端需要读取时，应在 `Access-Control-Expose-Headers` 中显式列出；仅在不携带凭证且实现允许时可使用 `*`。
- 是否已经因 `Authorization`、非 safelisted `Content-Type` 或请求方法触发预检，会影响新增请求 ID 字段是否产生额外网络往返。

## 7. W3C Trace Context 详解（按需阅读）

### 7.1 规范范围与成熟度

W3C Trace Context 定义如何在分布式系统的进程和网络边界之间传播追踪上下文。它解决的是不同追踪实现之间的上下文互操作，不定义 trace 的采集协议、存储格式、查询界面、保留期限或公共 API 支持编号。

截至 2026-07-21，相关规范状态如下：

| 规范 | 状态 | 主要内容 |
| --- | --- | --- |
| [Trace Context Level 1](https://www.w3.org/TR/trace-context/) | W3C Recommendation | 稳定定义 `traceparent`、`tracestate`、传播模型、隐私与安全要求 |
| [Trace Context Level 2](https://www.w3.org/TR/trace-context-2/) | Candidate Recommendation Draft，2024-03-28 | 在 Level 1 基础上补充 Trace ID / Span ID 生成要求和 random Trace ID 标志；仍属于进行中的规范 |
| [W3C Baggage](https://www.w3.org/TR/baggage/) | Candidate Recommendation Snapshot | 独立定义应用级键值属性的传播，不属于 Trace Context 本身 |

Level 1 和 Level 2 都使用 `traceparent` version `00`。这里的 “Level 2” 是规范修订级别，不是 `traceparent.version` 的值。不能因为使用 Level 2 规则就把协议版本写成 `01` 或 `02`。

当前 [OpenTelemetry Propagators API](https://opentelemetry.io/docs/specs/otel/context/api-propagators/#w3c-trace-context-requirements) 要求 W3C Trace Context propagator 按 Level 2 解析 `traceparent` 和 `tracestate`。由于 Level 2 尚未成为 W3C Recommendation，对外协议文档若依赖其 random flag，应明确规范版本和所用 SDK 的兼容范围。

### 7.2 Trace Context 能做什么、不能做什么

Trace Context 提供两个互补的 HTTP 请求字段：

- `traceparent`：跨厂商通用的固定格式，描述当前请求在 trace 图中的位置。
- `tracestate`：可选的厂商专用状态，使多个追踪系统可以在同一条 trace 中保留各自信息。

它能够：

- 让多个服务把各自 span 归入同一条 trace。
- 通过 span 的父子关系表示同步调用、扇出、嵌套和重试。
- 传播有限的采样状态。
- 为 trace 与日志关联提供稳定的 trace/span 标识。

它不负责：

- 标识可重试的业务操作或提供幂等语义。
- 为每个公共 API 响应定义客户支持编号。
- 传播任意业务属性；这属于独立的 Baggage 或应用协议。
- 保证 span 已经采集、导出或在追踪后端中保留。
- 认证调用方，证明 Trace ID 的来源，或保证外部上下文可信。

### 7.3 `traceparent` 格式

version `00` 的 `traceparent` 固定为 55 个小写 ASCII 字符：

```text
traceparent: 00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01
             │  │                                │                └─ trace-flags：2 个十六进制字符 / 1 字节
             │  │                                └─ parent-id：16 个十六进制字符 / 8 字节
             │  └─ trace-id：32 个十六进制字符 / 16 字节
             └─ version：2 个十六进制字符 / 1 字节
```

| 字段 | version `00` 约束 | 语义 |
| --- | --- | --- |
| `version` | 两个小写十六进制字符；当前为 `00`；`ff` 非法 | 决定剩余字段的解析规则 |
| `trace-id` | 32 个小写十六进制字符；全零非法 | 标识整条分布式 trace；生成方应满足规范的唯一性要求 |
| `parent-id` | 16 个小写十六进制字符；全零非法 | 调用方所知的当前请求父执行单元，通常是调用方 Span ID |
| `trace-flags` | 两个小写十六进制字符，按位解释 | 传播采样等有限提示 |

对 version `00`，大小写不仅是展示风格：值中的十六进制字母必须是小写。字段名本身仍按 HTTP 规则不区分大小写，并建议发送为小写 `traceparent`。

高于 `00` 的未来版本可能追加字段。参与追踪的实现需要按版本兼容规则解析已知前缀，不能假设所有未来值仍恰好是 55 个字符，也不能解释未知字段。实际实现应使用维护中的 propagator，而不是自行切割字符串。

`traceparent` 的语法定义单个值，而不是逗号分隔列表。发送方不应生成多行或多个 `traceparent`；中间件将多个值合并后不会得到合法的 version `00` 格式。`tracestate` 则明确允许多行并规定了合并顺序，两者不能采用相同的 HTTP 多值字段处理逻辑。

### 7.4 Trace ID、Parent ID 与本地 Span ID

`parent-id` 最容易被误解。它不是接收方服务的请求 ID，也不是接收方即将创建的 server Span ID，而是调用方传播过来的父执行单元 ID。

```text
Service A
  client span: trace=t1, span=a1
       │
       │ traceparent: 00-t1-a1-01
       ▼
Service B
  server span: trace=t1, span=b1, parent=a1
       │
       │ traceparent: 00-t1-b1-01
       ▼
Service C
  server span: trace=t1, span=c1, parent=b1
```

图中的 `t1` 代表 32 个十六进制字符，`a1`、`b1`、`c1` 代表各自完整的 16 字符 Span ID。处理过程为：

1. A 创建 client span，并在发往 B 的请求中把 A 的 Span ID 写入 `parent-id`。
2. B 提取远程上下文，创建新的 server span；它复用 Trace ID，但生成新的本地 Span ID。
3. B 调用 C 时，把 B 当前 Span ID 写入新的出站 `traceparent.parent-id`。
4. C 因而能建立 `a1 → b1 → c1` 的因果关系。

同一 trace 下可以有很多 HTTP 请求和 span。`trace-id` 因此不能天然表示“单个 HTTP 请求”，入站 `parent-id` 也不能替代接收方的本地请求尝试 ID。

Level 2 建议 Span ID 在一条 trace 内唯一并随机生成。它不应由 Trace ID、请求 ID、数据库序列或可识别主机的信息直接推导；全零 Span ID 在 `traceparent` 中非法。

### 7.5 `trace-flags` 与采样

`trace-flags` 是位集合，不能使用 `flags == 1` 判断采样：

| 位 | 掩码 | 含义 | 规范状态 |
| --- | ---: | --- | --- |
| 最低位 | `0x01` | `sampled`：调用方可能记录了 trace 数据 | Level 1 和 Level 2 |
| 次低位 | `0x02` | `random-trace-id`：至少 Trace ID 最右侧 7 字节均匀随机或伪随机 | Level 2 草案 |
| 其他位 | — | 保留，当前发送方应置零 | 预留 |

例如 `03` 同时设置了 sampled 和 random 标志；判断 sampled 应使用 `(flags & 0x01) != 0`。

`sampled=1` 是传播给下游的提示，不是以下任何保证：

- 不保证当前服务一定记录 span。
- 不保证每个下游服务都记录 span。
- 不保证 exporter 成功发送数据。
- 不保证追踪后端仍保留数据。
- 不授权外部调用方强制服务产生高成本追踪数据。

接收方仍可根据负载、租户、认证状态和本地策略调整采样。按照 Trace Context 的变更规则，只有同时更新 `parent-id` 时才能改变 sampled bit。即使本地不记录 span，也可以继续传播 Trace Context，使下游获知采样决策并让日志保留关联字段。尾部采样、错误触发采样和更复杂的厂商状态不能由 sampled 单一 bit 完整表达。

Level 2 的 random flag 表示 Trace ID 最右侧至少 56 位具有均匀随机性。继续同一个 trace 时，该标志位必须保持不变；未设置并不等于 Trace ID 一定不随机。由于这是 Level 2 草案新增的语义，不能假定所有旧 SDK 都识别它。

### 7.6 `tracestate` 的作用与限制

`tracestate` 是 `traceparent` 的可选伴随字段，用于追踪厂商的不透明状态，例如厂商自己的 trace 标识或采样信息：

```http
traceparent: 00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01
tracestate: rojo=00f067aa0ba902b7,congo=t61rcWkgMzE
```

关键规则：

- `tracestate` 不能脱离有效的 `traceparent` 使用。没有 `traceparent`，或 `traceparent` 无法解析时，应丢弃 `tracestate`。
- `tracestate` 解析失败不能反过来使有效的 `traceparent` 失效；实现可丢弃非法条目或整个 `tracestate`。
- 一个列表最多 32 个成员，每个 key 和 value 最长 256 个字符，同一个 key 不能重复。
- 左侧条目表示最近修改的追踪系统。新增或更新条目时移到最左侧，未修改条目的相对顺序必须保留。
- 可以发送多行 `tracestate`，但接收方必须按 HTTP 字段顺序规则合并；能发送单行时优先单行。
- 规范要求实现应至少支持传播合并后 512 个字符。512 是最低传播能力，不是统一的最大长度。
- 因容量限制截断时必须删除完整条目，不能截断某个 value；规范给出了优先移除过长条目、再从右侧移除旧条目的规则。

`tracestate` 不是通用业务元数据容器。租户、用户、实验分组、请求 ID 或业务标签若需要传播，应使用经过安全审查的应用协议，而不是占用厂商追踪状态。只有当某个请求 ID 已被明确建模为跨服务 Correlation ID 时，才可进一步评估使用 W3C Baggage；服务本地请求尝试 ID 不应通过 Baggage 传播。

### 7.7 接收、参与和转发模型

Trace Context 区分“转发 trace”和“参与 trace”：

- **转发：** 代理或中间件不创建自己的 span，原样传递有效的 `traceparent` 和 `tracestate`。
- **参与：** 服务创建当前 span，在每个出站请求中使用新的 `parent-id`，并可更新自己拥有的 `tracestate` 条目。

典型处理规则如下：

| 入站情况 | 参与追踪的处理 | 出站结果 |
| --- | --- | --- |
| 没有 `traceparent` | 创建新的 Trace ID 和当前 Span ID；单独出现的 `tracestate` 无效并丢弃 | 为下游注入新的 `traceparent`，可创建 `tracestate` |
| `traceparent` 有效 | 提取远程上下文，以其 Parent ID 作为远程父节点，创建新的本地 span | 保留 Trace ID，使用当前 Span ID 作为新的 Parent ID |
| `traceparent` 非法 | 将其视为没有有效上游上下文，丢弃关联 `tracestate` | 如需向下游传播，启动新的 trace |
| 仅转发、不参与 | 不创建 span，不分析或修改已知上下文 | 原样转发两个字段；`traceparent` 未变时不得修改 `tracestate` |
| 在信任边界重启 | 生成新的 Trace ID、Span ID 和 flags，通常清理外部 `tracestate` | 内部形成新的 trace；另行记录内外 trace 映射 |

无效的追踪字段通常不应导致业务请求返回 `400`。W3C 的处理模型是忽略无效上下文并在需要时启动新 trace；追踪元数据错误不应成为业务 API 的可用性依赖。

参与方允许的 `traceparent` 变更主要是更新 Parent ID、在同时更新 Parent ID 时调整 sampled bit、重启 trace，以及按兼容规则降级未知高版本。继续同一 trace 时，Level 2 的 random flag 必须保持不变。不要对 Trace ID、flags 或字段布局做未定义的私有改写。

### 7.8 请求传播与响应字段

Trace Context 核心规范定义的是 HTTP **请求**上下文传播。它不要求服务端把 `traceparent` 或 `tracestate` 放入响应，也没有把响应中的这些字段定义为公共请求支持编号。

直接回显入站 `traceparent` 通常没有预期语义，因为其中的 `parent-id` 属于调用方 span，而不是服务端当前 span。如果某个系统需要在响应中暴露 trace 信息，应另行明确：

- 返回的是入站 Trace ID、服务端当前 Span ID，还是安全边界内重启后的 Trace ID。
- 调用方能否访问相应追踪后端，以及该 ID 的保留期限。
- 是否通过 CORS 暴露给浏览器 JavaScript。
- 是否会泄露内部可观测性厂商、拓扑或跨请求相关性。

W3C 规范的隐私章节只说明“当实现选择在响应中包含这些字段时”应谨慎限制接收者，不等于规定必须返回。面向客户支持的响应 `Request-Id` 仍是独立的 API 设计选择。

### 7.9 与 W3C Baggage 的边界

[W3C Baggage](https://www.w3.org/TR/baggage/) 是独立于 Trace Context 的传播格式：

```http
baggage: tenant=example,experiment=checkout-v2
```

| 字段 | 所属协议 | 内容 | 是否应包含业务属性 |
| --- | --- | --- | --- |
| `traceparent` | Trace Context | 通用 Trace ID、Parent ID、flags | 否 |
| `tracestate` | Trace Context | 追踪厂商专用的不透明状态 | 否 |
| `baggage` | W3C Baggage | 应用定义的键值属性 | 可以，但必须经过安全和隐私审查 |

OpenTelemetry 的预配置平台通常组合 Trace Context 和 Baggage propagator，所以三个字段可能同时出现；这不表示 Baggage 是 Trace Context 的组成部分。

Baggage 通常按配置向下游传播，可能跨越组织和安全边界；实现可以按规范限制和边界策略删除条目。不得放入凭证、API key、PII 或不希望被外部系统看到的信息。把某个请求 ID 放入 Baggage，会使它承担跨服务 Correlation ID 语义，不再是某个服务的本地请求尝试 ID，并增加字段体积和传播治理成本。

### 7.10 HTTP 之外与异步执行

W3C Trace Context 本身定义 HTTP 字段绑定。[Trace Context Protocols Registry](https://www.w3.org/TR/trace-context-protocols-registry/)列出了 Binary、AMQP、MQTT 等其他协议的序列化方案。消息队列、事件和任务系统不能假定原始 HTTP 字段一定会被正确保存，应使用对应传输协议的 propagator 或消息属性约定。

异步执行还需要处理进程内 Context 生命周期：

- 在线程池、协程、回调或任务调度时捕获并恢复当前 Context，否则日志和出站调用可能丢失 Trace ID / Span ID。
- 一个消费操作对应一个明确上游时，可以使用父子关系。
- 批处理、合并多个消息或已有另一个活动上下文时，一个 span 只能有一个 parent；其他因果关系通常应建模为 span links，而不是强行选择一个请求 ID 作为共同父节点。
- 消息的 `message.id`、任务的 `job.id` 与 Trace ID 各自保留独立语义。

### 7.11 信任边界、安全与隐私

所有入站 Trace Context 都是不可信输入。规范要求检查长度和字符内容，并讨论了以下风险：

- 调用方伪造 Trace ID，制造碰撞或污染不同租户的可观测性数据。
- 恶意设置 sampled bit，增加记录、导出和 SaaS 追踪成本。
- Trace ID 使下游能够关联同一事务中的多个请求，形成隐私和跨域关联风险。
- `tracestate` 可能暴露追踪厂商、版本或私有状态。
- 把内部上下文传播到外部服务，可能泄露内部架构或业务关系。

可采用的控制包括：

- 使用标准 propagator 严格解析，限制总长度，不把字段原文未经处理地写入日志。
- 按认证状态、租户和本地资源预算决定采样，不把外部 sampled bit 当作命令。
- 在明确的安全边界忽略、清洗或重启 trace，并记录外部 Trace ID 到内部 Trace ID 的受控映射。
- 清除不应跨边界的 `tracestate` 和 `baggage` 条目。
- 仅向参与该 trace 且被允许的响应调用方暴露 trace 信息。
- 不在 `traceparent`、`tracestate` 或 Baggage 中放置 PII、凭证或机密数据。

重启 trace 能隔离风险，但会中断端到端 trace。是否重启应由显式的信任边界策略决定，而不是由各服务任意决定。

### 7.12 OpenTelemetry 实现与日志关联

OpenTelemetry 使用 propagator 的 `Extract`/`Inject` 操作从入站载体提取上下文，并向出站 HTTP 请求或消息注入上下文。应用通常应依赖框架埋点和官方 propagator，不应自行拼接 `traceparent`。

要形成完整链路，需要同时满足：

1. 所有入口提取远程 Context，并创建正确的 server/consumer span。
2. 所有出口从对应的 client/producer span 上下文向出站请求注入 Context。
3. 进程内异步边界正确传递当前 Context。
4. 日志在 span 活跃期间记录 `trace_id` 和当前 `span_id`。
5. 网关、服务网格与应用埋点的 span 创建规则协调，避免重复或错误父子关系。
6. 即使 trace 未采样，也按策略在访问日志中保留关联 ID。
7. 通过集成测试验证正常请求、重试、异步任务、非法字段和信任边界重启。

Trace Context 只负责传播，OpenTelemetry 还负责内存中的 Context、span 生命周期、日志关联和导出。采用 W3C 字段并不自动意味着系统已经具备可用的分布式追踪。

### 7.13 与请求 ID 的关系

| 属性 | 自定义请求 ID | W3C Trace ID | `traceparent.parent-id` / 本地 Span ID |
| --- | --- | --- | --- |
| 通用标准 | 没有统一标准 | W3C Trace Context | W3C Trace Context |
| 典型范围 | 由 API 契约定义，常见为一次入站请求尝试 | 整条分布式 trace | trace 中一个执行单元 |
| 跨服务是否保持不变 | 由自定义规则决定 | 是，除非重启 trace | 否；每个 span 使用新值 |
| 能否单独表达父子关系 | 不能 | 不能 | 不能；各 span 的自身 ID 与 parent 引用共同形成关系 |
| 是否包含采样提示 | 通常不包含 | 不包含 | 不包含；采样提示单独位于 `trace-flags` |
| 是否适合作为公共支持编号 | 可以，但必须由 API 明确定义 | 取决于暴露与保留策略 | 通常不适合 |

如果唯一目标是跨服务调用关系和日志关联，额外的请求侧 `Request-Id` 往往只重复 Trace Context 的部分能力。若还需要公共支持编号、调用方发送前已知的关联 ID、独立于追踪存储的日志索引，或精确标识单个服务的请求尝试，则自定义请求 ID 仍有价值。具体选择见第 12 节。

## 8. ID 值格式

### 8.1 方案比较

| 格式 | 文本长度 | 有效随机/可变信息 | 优势 | 局限 |
| --- | ---: | ---: | --- | --- |
| UUIDv4 | 36 字符 | 122 个随机位 | RFC 标准；库支持广；不含时间和节点信息；易于严格校验 | 比紧凑编码长；随机顺序不利于数据库 B-tree 局部性 |
| UUIDv7 | 36 字符 | 48 位毫秒时间戳和最多 74 位随机/单调信息 | RFC 标准；按时间排序；写入索引的局部性较好 | 暴露大致生成时间；需要处理时钟回拨和同毫秒高并发；随机空间小于 v4 |
| W3C Trace ID | 32 字符 | 128 位标识空间；推荐随机生成 | 已存在于追踪上下文；固定小写十六进制；比 UUID 文本短 | 语义是 trace 而非单次请求；全零非法；不带 UUID 版本/variant |
| 128-bit 随机 Base64url | 22 字符（无填充） | 128 个随机位 | 紧凑；适合 URL 和 HTTP 字段 | 自定义契约；生成、编码、大小写和填充规则必须自行统一 |
| ULID | 26 字符 | 48 位毫秒时间戳和 80 位随机信息 | 紧凑、可排序、可读性较好 | 不是 IETF 标准；时间泄露和单调生成规则需要评估；库行为可能不同 |
| 递增整数或数据库序列 | 可变 | 由中心序列决定 | 最短、排序简单、索引友好 | 泄露请求量和顺序；跨区域协调困难；易猜测；不适合作为公开的全局标识 |

### 8.2 UUIDv4

[RFC 9562 §5.4](https://www.rfc-editor.org/rfc/rfc9562.html#section-5.4) 定义 UUIDv4。其标准文本形式为 36 个字符；版本位和 variant 占 6 位，其余 122 位来自随机或伪随机数据。

若 API 规定输出小写，可使用以下约束：

```regex
^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$
```

RFC 9562 的 UUID 文本语法允许大小写十六进制。API 可以规定统一输出小写，但接收方是否同时接受大写应在契约中明确。生成器宜使用密码学安全伪随机数生成器（CSPRNG）；UUID 不应被当作授权凭证或不可猜测的安全能力。

### 8.3 UUIDv7

[RFC 9562 §5.7](https://www.rfc-editor.org/rfc/rfc9562.html#section-5.7) 定义 UUIDv7：最高 48 位是 Unix epoch 毫秒时间戳，其余空间在扣除版本和 variant 后有 74 位，可用于随机数、亚毫秒时间和单调计数器。

小写文本约束示例：

```regex
^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$
```

对仅进入日志、很少作为数据库聚簇索引的请求 ID，UUIDv7 的排序优势可能有限；对高吞吐持久化索引则可能有价值。其顺序只近似生成时间，受时钟偏差、回拨和并发影响，不能表示跨节点因果顺序或严格全序。是否能接受时间信息暴露也应单独评估。

### 8.4 W3C Trace ID

W3C Trace Context 定义 Trace ID 为 16 字节、32 个小写十六进制字符，且不能全为零：

```regex
^(?!0{32}$)[0-9a-f]{32}$
```

它不等同于去掉连字符的 UUID：Trace ID 没有 UUID 的版本和 variant 位。若采用该格式作为自定义 ID，应避免把它误称为 UUID；若值实际来自追踪上下文，则应保留 trace 语义。

### 8.5 自定义字符串

允许调用方提交任意字符串可以兼容更多客户端，但也把唯一性、规范化和安全责任推给服务端。若确有此需要，契约至少应规定：

- 明确最大长度，例如 64 或 128 个 ASCII 字符，而不是无限制接受。
- 使用窄字符集，例如 `[A-Za-z0-9._~-]`；拒绝 CR、LF、NUL、空白和其他控制字符。
- 不进行可能产生碰撞的静默截断。
- 原始客户端值与服务侧请求尝试 ID 分开保存。
- 是否区分值的大小写，以及代理或 SDK 是否会规范化。

最大长度没有通用标准。若没有兼容任意客户端 ID 的需求，固定 UUID 或固定 128-bit 编码比“最长 255 字符的任意字符串”更容易验证和运维。

## 9. 生命周期与边界情况

### 9.1 客户端重试

若自定义请求 ID 标识一次 HTTP 请求尝试，每次重试应生成新值；幂等键或另行定义的逻辑操作 ID 保持不变。若采用 AIP-155，客户端要让同一请求的重试获得幂等保证，需要复用 `request_id`。

```text
logical_operation_id = O1

attempt 1: attempt_request_id = R1, timeout
attempt 2: attempt_request_id = R2, 200 OK
```

示例中的 `attempt_request_id` 是自定义的请求尝试 ID，不是 AIP-155 字段。如果重试继续使用 `R1`，该值的范围已经覆盖一组重试尝试，不能再宣称它唯一标识单次尝试；契约应另行将其定义为幂等键、逻辑操作 ID 或其他明确对象。

### 9.2 幂等重放

幂等层可能保存并重放原始响应。若连同原始 `Request-Id` 一起重放，多个 HTTP 请求会共享一个 ID。可选语义包括：

- **每次尝试 ID：** 幂等层只重放业务状态码和响应体，在响应出口生成新的请求尝试 ID。
- **原始处理 ID：** 重放原始处理 ID，表示“本响应来自哪次实际业务处理”；另生成 replay/attempt ID 标识当前请求。

两种方式都可实现，但必须写入契约并反映在日志字段中。

采用 AIP-155 时，客户端提供的 `request_id` 用于识别重复请求并触发幂等处理。服务端检测到重复请求后应返回先前成功响应；如果历史资源状态已不可还原，可以返回资源当前状态。AIP-155 不要求把该 ID 写入重放的响应。

### 9.3 HTTP 缓存

共享缓存若保存 `Request-Id` 响应字段，后续 cache hit 可能重复返回同一值；若响应回显客户端值，还可能把一个客户端的 ID 返回给另一个客户端。可选策略是由缓存入口为每次请求重写、禁止共享缓存，或使用 `Vary: Request-Id` 区分缓存键。最后一种方式通常会造成缓存碎片。若保留源站 ID，则名称和文档必须明确它标识的是源站生成响应的处理过程，而非每次缓存命中。

### 9.4 重定向

一次重定向会产生新的 HTTP 请求。客户端若按请求尝试建模，应为每一跳生成新的请求尝试 ID，并用 Trace ID 或逻辑操作 ID 关联整个重定向过程。

### 9.5 批处理、流和异步任务

- 对批量 API，外层请求尝试 ID 标识整个 HTTP 请求尝试。AIP-155 `request_id` 可以按具体契约标识外层批量请求的重复提交；若子请求也定义该字段，则必须兑现单项跨批量请求的幂等保证。
- AIP-233、AIP-234 和 AIP-235 要求异步批量方法在 `Operation.metadata.failed_requests` 中以原请求数组下标关联失败项；不要仅为响应关联引入不具备幂等保证的子请求 `request_id`。
- 流式 HTTP/RPC 调用的请求 ID 标识该次流调用，而不是底层传输连接。连接级和消息级定位应分别使用连接 ID 与消息/事件 ID。
- 对异步任务，请求尝试 ID 只标识“提交任务”这次尝试；AIP-155 `request_id` 可跨提交重试复用。任务后续执行应使用任务/操作 ID，并通过 span link 或显式字段与提交请求关联。

### 9.6 早期故障

只有经过 ID 生成点的请求才能获得服务侧请求尝试 ID。DNS、TCP/TLS 建连失败、上游 CDN 拒绝和网关解析失败可能发生在生成点之前。除非整个入口链路都能满足保证，否则文档不应承诺所有失败一定返回请求 ID。

## 10. 安全、隐私与运维要求

### 10.1 将外部 ID 视为不可信输入

- 校验格式和长度，再写入结构化日志、追踪属性或数据库。
- 拒绝 CR/LF、NUL 和控制字符，避免日志伪造、HTTP 字段注入和解析差异。
- 不把外部 ID 直接用作文件名、查询语句片段或不带命名空间的全局唯一键。
- 对重复 ID 仍保留时间、调用方、服务和服务侧请求尝试 ID，避免查询结果被错误合并。

### 10.2 幂等标识的专用控制

AIP-155 `request_id` 或其他幂等键还需要以下控制：

- 去重作用域至少应包含认证主体或租户、方法和目标资源，避免跨租户或跨操作误重放。
- 规定保留窗口、容量上限和过期行为，防止去重存储被耗尽。
- 对同一 ID 携带不同请求内容的情况比较请求指纹，并返回明确的冲突结果；不能静默重放不匹配的响应。
- 幂等结果的读取仍需经过身份认证和授权。

### 10.3 不承载业务或敏感信息

请求 ID 不应编码用户 ID、租户、主机名、路由、访问令牌或其他 PII。即使 UUIDv4 看似随机，[RFC 9562 §8](https://www.rfc-editor.org/rfc/rfc9562.html#section-8) 也明确指出 UUID 不能被假设为难以猜测，不能作为“持有即授权”的安全能力。

支持系统按请求 ID 查询数据时，仍必须执行身份认证和授权；知道 ID 不应自动获得请求详情。

### 10.4 信任边界与追踪滥用

[W3C Trace Context 的安全章节](https://www.w3.org/TR/trace-context/#security)指出，恶意调用方可以伪造 Trace ID 或采样标志，污染监控数据、增加追踪开销或推高 SaaS 费用。入口可以验证、忽略或重启外部 trace，并对采样实施本地限制。普通客户端请求 ID 也应采用同样的不可信输入原则。

### 10.5 日志与指标基数

请求 ID 天然是高基数字段：

- 适合作为日志、trace 和事件的可检索属性。
- 不应作为常规指标标签，否则会造成时序数量膨胀和成本失控。
- 日志平台应根据查询方式选择索引、保留期限和脱敏策略，而不是默认永久索引所有 ID。

## 11. 建议的结构化日志模型

不要把不同范围的标识全部塞进含义模糊的 `correlation_id`。可以分别记录：

```json
{
  "request.id": "8f590278-8da3-4d9f-a0f8-12c585f58738",
  "client_request.id": "f131ec76-aeaf-4c11-9c47-1235f6d393bb",
  "trace_id": "4bf92f3577b34da6a3ce929d0e0e4736",
  "span_id": "00f067aa0ba902b7",
  "http.request.method": "POST",
  "url.path": "/widgets",
  "http.response.status_code": 201
}
```

字段含义应保持稳定：

- `request.id`：当前服务边界内的一次入站请求尝试。
- `client_request.id`：调用方提交的普通关联 ID，仅用于关联，不作为服务侧请求主查询键。
- `trace_id`：整条分布式 trace。
- `span_id`：当前执行单元。
- 逻辑操作和异步任务分别使用 `operation.id`、`job.id` 或其他明确字段。AIP-155 `request_id` 应记录为 `idempotency.key` 或语义等价的专用字段，而不是普通 `client_request.id`。

OpenTelemetry 的日志模型支持顶层 TraceId 和 SpanId；输出到非 OTLP JSON 日志时，可按其兼容性规范使用 `trace_id` 和 `span_id`。

## 12. 按需求选择方案

| 主要需求 | 可优先评估的方案 | 需要额外注意 |
| --- | --- | --- |
| 公共 API 返回可供客户支持查询的编号 | 服务侧生成并在响应中返回请求 ID | 覆盖错误路径；CORS 暴露；缓存和幂等重放 |
| 客户端在发出请求前就需要关联值 | 客户端关联 ID，最好与服务侧请求尝试 ID 分离 | 严格校验；每次尝试还是每次操作；预检 |
| 变更类 API 需要在网络故障后安全重试 | AIP-155 `request_id` 或其他明确定义的幂等协议 | 同一请求的重试复用；服务端去重与结果保存窗口；不同请求内容的冲突规则 |
| 跨服务还原调用树、扇出、重试和耗时 | W3C Trace Context | 埋点完整性；采样；信任边界；日志注入 Trace ID / Span ID |
| 旧系统只支持日志全文检索 | 透传一个范围明确的 Correlation ID | 接受它只能提供粗粒度关联，并规划向 trace 迁移 |
| 每个服务只需精确定位自己的入站请求 | 服务本地请求尝试 ID | 跨服务问题需要 trace 或映射 |
| 同时需要公共支持编号和内部分布式追踪 | 响应请求 ID + W3C Trace Context | 统一字段与映射查询入口 |
| 希望只维护一个 ID | 明确定义它标识请求尝试、逻辑操作还是 trace | 不要以减少字段为代价混淆生命周期 |

决策时应先回答以下问题，而不是先选择字段名：

1. ID 唯一标识的是一次 HTTP 尝试、一个业务操作，还是一条分布式 trace？
2. 谁必须在什么时间知道它：发送前、服务端接收后，还是响应后？
3. 调用方是否可信？跨越哪些网关、租户和组织边界？
4. 是否存在客户端重试、服务端重试、扇出、异步任务、缓存或幂等重放？
5. 排障入口是日志搜索、追踪查询界面、客户支持系统，还是客户端抓包？
6. ID 是否需要对浏览器 JavaScript 可读写？
7. 追踪未采样、trace 已过期或追踪后端不可用时，是否仍需定位请求？

## 13. API 契约应明确的内容

无论最终选择哪种方案，规范至少应包含：

- **字段名与方向：** 请求、响应或二者都有。
- **标识对象：** 单次请求尝试、逻辑操作、trace 或其他范围。
- **生成方：** 客户端、边缘网关、服务端或追踪 SDK。
- **格式：** UUIDv4、UUIDv7、W3C Trace ID 或完整的自定义语法。
- **唯一性与碰撞要求：** 作用域是单服务、单租户、部署环境还是全局；是否要求检测碰撞。
- **重试规则：** 新建还是复用；与具体幂等字段或协议的关系。
- **外部值策略：** 保留、替换或分离；非法值和重复字段如何处理。
- **传播规则：** 传播到哪些服务、协议和异步任务；何时停止。
- **响应规则：** 哪些成功和错误响应必须返回；是否回显客户端值。
- **日志规则：** 使用哪些结构化字段，保留多久，如何查询映射。
- **安全规则：** 长度、字符集、CSPRNG、授权、隐私和高基数控制。
- **浏览器规则：** `Access-Control-Allow-Headers` 与 `Access-Control-Expose-Headers`。

## 14. 代表性实践

这些案例用于说明可行模式，不表示某一种模式是通用标准：

- [Google AIP-155 Request identification](https://google.aip.dev/155)：API 可在请求消息中定义由客户端提供的可选 `request_id`；服务端接受该字段后必须保证幂等。
- [Google AIP-193 Errors](https://google.aip.dev/193) 与 [固定版本的 `google.rpc.RequestInfo`](https://github.com/googleapis/googleapis/blob/5f933a6c53e57f87e47e3725fceca08cf24b5b16/google/rpc/error_details.proto#L298-L308)：AIP-193 本身不定义请求 ID；其外链 Proto 中的 `RequestInfo.request_id` 是由生成服务解释的诊断 ID，与 AIP-155 字段没有规范规定的关系。
- [OASIS Repeatable Requests 1.0](https://docs.oasis-open.org/odata/repeatable-requests/v1.0/cs01/repeatable-requests-v1.0-cs01.html)：使用 `Repeatability-Request-ID` 等 HTTP 字段定义重复请求协议。
- [Stripe Request IDs](https://docs.stripe.com/api/request_ids)：服务端为 API 请求关联标识，通过响应 `Request-Id` 提供给调用方，用于 Dashboard 日志和支持排障。
- [Envoy `x-request-id`](https://www.envoyproxy.io/docs/envoy/latest/configuration/http/http_conn_man/headers.html#x-request-id)：网关生成并传播 ID；可按请求是否来自外部以及配置决定替换或保留已有值。
- [Azure common headers](https://learn.microsoft.com/en-us/rest/api/datacatalog/common-headers-and-parameters)：用 `x-ms-client-request-id` 关联客户端活动，同时用 `x-ms-request-id` 标识服务端请求。
- [OpenTelemetry Logs](https://opentelemetry.io/docs/specs/otel/logs/)：通过 TraceId 和 SpanId 将日志与 trace 及跨组件执行上下文关联。

## 15. 参考资料

- [Google Cloud General AIPs](https://google.aip.dev/general)
- [AIP-127: HTTP and gRPC Transcoding](https://google.aip.dev/127)
- [AIP-133: Standard methods: Create](https://google.aip.dev/133)
- [AIP-148: Standard fields](https://google.aip.dev/148)
- [AIP-155: Request identification](https://google.aip.dev/155)
- [AIP-193: Errors](https://google.aip.dev/193)
- [AIP-194: Automatic retry configuration](https://google.aip.dev/194)
- [`google.rpc.RequestInfo` in `error_details.proto`（固定提交）](https://github.com/googleapis/googleapis/blob/5f933a6c53e57f87e47e3725fceca08cf24b5b16/google/rpc/error_details.proto#L298-L308)
- [RFC 9110: HTTP Semantics，Field Names](https://www.rfc-editor.org/rfc/rfc9110.html#section-5.1)
- [RFC 9113: HTTP/2，HTTP Fields](https://www.rfc-editor.org/rfc/rfc9113.html#section-8.2)
- [RFC 9114: HTTP/3，HTTP Fields](https://www.rfc-editor.org/rfc/rfc9114.html#section-4.2)
- [RFC 6648: Deprecating the “X-” Prefix](https://www.rfc-editor.org/rfc/rfc6648.html)
- [IANA Hypertext Transfer Protocol Field Name Registry](https://www.iana.org/assignments/http-fields/http-fields.xhtml)
- [OASIS Repeatable Requests Version 1.0](https://docs.oasis-open.org/odata/repeatable-requests/v1.0/cs01/repeatable-requests-v1.0-cs01.html)
- [IETF draft: The Idempotency-Key HTTP Header Field](https://datatracker.ietf.org/doc/draft-ietf-httpapi-idempotency-key-header/)
- [W3C Trace Context Level 1](https://www.w3.org/TR/trace-context/)
- [W3C Trace Context Level 2](https://www.w3.org/TR/trace-context-2/)
- [W3C Trace Context Level 2 publication history](https://www.w3.org/standards/history/trace-context-2/)
- [W3C Trace Context Protocols Registry](https://www.w3.org/TR/trace-context-protocols-registry/)
- [W3C Baggage](https://www.w3.org/TR/baggage/)
- [OpenTelemetry Context Propagation](https://opentelemetry.io/docs/concepts/context-propagation/)
- [OpenTelemetry Propagators API](https://opentelemetry.io/docs/specs/otel/context/api-propagators/)
- [OpenTelemetry Logging](https://opentelemetry.io/docs/specs/otel/logs/)
- [OpenTelemetry Trace Context in non-OTLP Log Formats](https://opentelemetry.io/docs/specs/otel/compatibility/logging_trace_context/)
- [RFC 9562: Universally Unique IDentifiers](https://www.rfc-editor.org/rfc/rfc9562.html)
- [Fetch Standard: CORS](https://fetch.spec.whatwg.org/#http-cors-protocol)
- [ULID specification](https://github.com/ulid/spec)

## 附录 A：General 目录 72 篇完整覆盖清单

下面保持 [General AIPs 目录](https://google.aip.dev/general)的分组和顺序。未特别标注的文档正文没有定义或引用请求 ID 或响应 ID 规范。

- **Meta（6）：** [AIP-1 AIP Purpose and Guidelines](https://google.aip.dev/1)、[AIP-2 AIP Numbering](https://google.aip.dev/2)、[AIP-3 AIP Versioning](https://google.aip.dev/3)、[AIP-200 Precedent](https://google.aip.dev/200)、[AIP-8 AIP Style and Guidance](https://google.aip.dev/8)、[AIP-9 Glossary](https://google.aip.dev/9)。
- **Process（2）：** [AIP-100 API Design Review FAQ](https://google.aip.dev/100)、[AIP-205 Beta-blocking changes](https://google.aip.dev/205)。
- **API Concepts（1）：** [AIP-111 Planes](https://google.aip.dev/111)。
- **Resource Design（9）：** [AIP-121 Resource-oriented design](https://google.aip.dev/121)、[AIP-122 Resource names](https://google.aip.dev/122)、[AIP-123 Resource types](https://google.aip.dev/123)、[AIP-124 Resource association](https://google.aip.dev/124)、[AIP-126 Enumerations](https://google.aip.dev/126)、[AIP-128 Declarative-friendly interfaces](https://google.aip.dev/128)、[AIP-129 Server-Modified Values and Defaults](https://google.aip.dev/129)、[AIP-156 Singleton resources](https://google.aip.dev/156)、[AIP-236 Policy preview](https://google.aip.dev/236)。
- **Operations（12）：** [AIP-130 Methods](https://google.aip.dev/130)、[AIP-131 Standard methods: Get](https://google.aip.dev/131)、[AIP-132 Standard methods: List](https://google.aip.dev/132)、[AIP-133 Standard methods: Create](https://google.aip.dev/133)（从 Create 幂等性角度引用 AIP-155）、[AIP-134 Standard methods: Update](https://google.aip.dev/134)、[AIP-135 Standard methods: Delete](https://google.aip.dev/135)、[AIP-136 Custom methods](https://google.aip.dev/136)、[AIP-151 Long-running operations](https://google.aip.dev/151)、[AIP-231 Batch methods: Get](https://google.aip.dev/231)、[AIP-233 Batch methods: Create](https://google.aip.dev/233)（讨论 child `request_id` 与 AIP-155 的潜在冲突）、[AIP-234 Batch methods: Update](https://google.aip.dev/234)（同前）、[AIP-235 Batch methods: Delete](https://google.aip.dev/235)（同前）。
- **Fields（13）：** [AIP-140 Field names](https://google.aip.dev/140)、[AIP-202 Fields](https://google.aip.dev/202)、[AIP-203 Field behavior documentation](https://google.aip.dev/203)、[AIP-141 Quantities](https://google.aip.dev/141)、[AIP-142 Time and duration](https://google.aip.dev/142)、[AIP-143 Standardized codes](https://google.aip.dev/143)、[AIP-144 Repeated fields](https://google.aip.dev/144)、[AIP-145 Ranges](https://google.aip.dev/145)、[AIP-146 Generic fields](https://google.aip.dev/146)、[AIP-147 Sensitive fields](https://google.aip.dev/147)、[AIP-148 Standard fields](https://google.aip.dev/148)（Further reading 指向 AIP-155）、[AIP-149 Unset field values](https://google.aip.dev/149)、[AIP-216 States](https://google.aip.dev/216)。
- **Design Patterns（17）：** [AIP-152 Jobs](https://google.aip.dev/152)、[AIP-153 Import and export](https://google.aip.dev/153)、[AIP-154 Resource freshness validation](https://google.aip.dev/154)、[AIP-155 Request identification](https://google.aip.dev/155)（核心规范）、[AIP-157 Partial responses](https://google.aip.dev/157)、[AIP-158 Pagination](https://google.aip.dev/158)、[AIP-159 Reading across collections](https://google.aip.dev/159)、[AIP-160 Filtering](https://google.aip.dev/160)、[AIP-161 Field masks](https://google.aip.dev/161)、[AIP-162 Resource Revisions](https://google.aip.dev/162)（Draft）、[AIP-163 Change validation](https://google.aip.dev/163)、[AIP-164 Soft delete](https://google.aip.dev/164)、[AIP-165 Criteria-based delete](https://google.aip.dev/165)、[AIP-210 Unicode](https://google.aip.dev/210)、[AIP-211 Authorization checks](https://google.aip.dev/211)、[AIP-214 Resource expiration](https://google.aip.dev/214)、[AIP-217 Unreachable resources](https://google.aip.dev/217)。
- **Compatibility and Versioning（4）：** [AIP-180 Backwards compatibility](https://google.aip.dev/180)、[AIP-181 Stability levels](https://google.aip.dev/181)、[AIP-182 External software dependencies](https://google.aip.dev/182)（Reviewing）、[AIP-185 API Versioning](https://google.aip.dev/185)。
- **Polish（5）：** [AIP-190 Naming conventions](https://google.aip.dev/190)、[AIP-191 File and directory structure](https://google.aip.dev/191)、[AIP-192 Documentation](https://google.aip.dev/192)、[AIP-193 Errors](https://google.aip.dev/193)（本身不定义请求 ID；所链接的外部标准 Proto 定义 `RequestInfo.request_id`）、[AIP-194 Automatic retry configuration](https://google.aip.dev/194)（涉及重试但不定义 ID）。
- **Protocol buffers（3）：** [AIP-127 HTTP and gRPC Transcoding](https://google.aip.dev/127)（决定字段的 HTTP 映射）、[AIP-213 Common components](https://google.aip.dev/213)、[AIP-215 API-specific protos](https://google.aip.dev/215)。

目录还配置了一个当前为空的 Miscellaneous 分组。上述统计包含 Draft AIP-162 和 Reviewing AIP-182，不包含 Cloud、Auth、Client libraries、Workspace、Actions on Google 等其他范围。
