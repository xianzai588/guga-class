# M4 发布收口工程证据

[工作单](ai-4.1-m4-workorder.md) · [评测工具](../ai-evaluation.md) · [验收记录模板](ai-4.1-acceptance-record.md)

2026-12-17 · `ai41/m3` · 工作树基点 `6ca048a45af5651d63ec5646781ca7c8d06ee0b3`。它与工作单标注的 `a193078` 之间只增加工作单。以下记录只使用仓库公开样本、回环服务和 Flutter 离屏测试。正式签名构建未完成，S7 尚有阻断。源码未提交，基点 SHA 不代表本次改动后的候选。

## 1. 文件与清理清单

生产代码仅改 4 个文件。按 `0482b7e..HEAD` 的变更、[M0 函数与回归对照](ai-4.1-m0-map.md)、当前 `lib/`、`test/`、`tool/` 的引用交叉检查。仅有定义、与退役调用链直接相关、确认没有历史读路径的成员才删除。没有删除、跳过或放宽既有测试。未改依赖、资源声明、业务协议、存储格式、应用思考初值或签名配置。

|文件或入口|处置与依据|回归或替代测试|
|---|---|---|
|[ai_settings.dart](../../lib/ai_settings.dart) 的 `loadAiEndpoint`|删除。原调用者 `ai_import.dart` 已直接加载 `AiProfiles`，保留分键读取、模型和窗口规则。同步纠正注释。|S3 早期分键、两套接口及自定义窗口往返，原有导入回归|
|[lookup_anchor.dart](../../lib/features/ai/generative_ui/lookup_anchor.dart) 的 `mentionsLookup`|删除。仅退役的按文字触发旧图修复使用。保留 `fromTask`、`followUp`、`allowsParameters`、`matches` 和下标校验。|[明确改单个目标时可沿用序列，变更下标和遇到歧义时不偷换含义](../../test/ai_agent_runtime_test.dart)|
|同文件的 `consistentWith`|删除。曾给旧补图器和旧回答判据检查散文。当前查找工具和旧图回放均无该调用。|同组「回放查找图和计算工具保留用户下标，拒绝错例」「随机数据查找轨迹与原生图解共用参数，非法运算、超预算和乱序拒绝执行」|
|[memory_protocol.dart](../../lib/features/ai/memory/memory_protocol.dart) 的 `memoryProtocolPrompt`|删除。旧提示要求直接输出记忆写入协议，正式路径已按授权提供工具及候选说明。历史协议隐藏和解析原样保留。|[M3B S1 空库自动记忆也先征得接口授权，拒绝后无候选写入、S5 显式工具确认再落盘](../../test/ai_memory_flows.dart)，S2 旧会话，S4 回环|
|同文件的 `supportedByUser`|删除。无调用的布尔包装。原句证据函数 `evidenceQuote` 及其条件、否定和极性判断保留。|同组 M3B S6 隐藏候选不可截去条件、错认转述或扮演者，英语陈述可接问题|
|[answer_format.dart](../../lib/features/ai/answer_format.dart) 的 `FormulaBuilder`|修复。Markdown 会将裸组件与后文分成不同的 Wrap 子项。仅行内改为可合并的 `WidgetSpan`，保留数学样式、字号、颜色、水平滚动、块级边距、背景与对齐。|[S8 正文、列表、流式及块级](../../test/ai_inline_formula_test.dart)、[原有公式回归](../../test/ai_visual_answer_test.dart)|

### 保留清单

下表用文件名简写路径。`edition.dart`、`ai_settings.dart`、`ai_endpoint.dart` 位于 `lib/`，助手主目录为 `lib/features/ai/`。表内列出的可疑成员即使目前没有正式调用者也未删除。

|范围与成员|处置与理由|
|---|---|
|`edition.dart` 的 `GUGA_EDITION`、`GUGA_UPDATES`，`aiBuiltinEnabled`，设置页的开发入口|保留。发行版能力、更新和本机预览仍在用。未发现 M0–M3 需要关闭的临时生成开关。旧模式选择、补图器和入站教学分档已在 M0 移除。|
|`Workbook.uiLanguage`、`savedUiLanguage`、`storedJsonLanguage`、`decodeJsonFences`、`isReadOnlyReplay`、`isGugaFigure`|保留。配置往返、无版本消息、旧格式和已标记 V2 使用不同解码边界。不能据此切回旧生成。|
|`assistant.dart` 的 `legacyLessonCard`、`_displayReply`、旧单次检索判断，`lesson.dart`、`lesson_view.dart`，`panels.dart` 的历史草稿回填|保留。老消息有 lesson 元数据、旧检索和无版本图文。旧建议最多填入草稿。|
|`answer.dart` 的原始 JSON、`guga-ui/guga_ui`、`guga-card/guga_card`、`svg`，`generative_ui/replay*.dart`、`decision_marker.dart`、`inline_steps.dart`|保留。JSONL、早期简写、文本图、候选标记、受限 SVG、旧空档与业务卡仍要隐藏内部协议和只读回放。|
|`generative_ui/` 的 parser、protocol、expression、state、registry、actions、renderer、teaching、plots、lookup、svg、vector、local_views 与配套校验|保留。旧消息解析、求值、控件、事件补丁与撤销、图元和业务权限仍有依赖。包括 `hasHeader/fatalError`、`addBytes/finishBytes`、`registeredTypes`、`brokenNear`、`gugaGeometryKindList`、旧 icon/tag、`canUndoPatch/applyPatch/undoLastPatch`。|
|`examples.dart`、`lang/preview_examples.dart`、`lang/preview_page.dart`、`lang/prefix.dart` 的 `initializedStates`、组件兼容属性|保留。教学示例、开发预览、公开夹具、增量解析和离屏工具共用。仅测试引用的 `gugaUiMinimal` 及 `gugaUiExample` 系列的 StudyPlanner、Gpa、ExamPriority、FreeTimeFilter、PlanComparison、TaskProgress、Stairs、Schedule、BinarySearchMiss、GeneralQuadratic 仍是旧协议的回归输入。M0 至今 `assets/`、`shaders/` 和 `pubspec.yaml` 无新增待移除资源。|
|`figureContext` 旧摘要、`HistoryFigure.inMessage`、`GugaUiStateRegistry.rememberControls/controlValues`、`TurnHistory` 和 `ChatSession.lessonStart/validTurnCount`|保留。旧图、旧读数、压缩边界、窗口和既有上下文回归仍需要。缓存与临时状态不回写存档。|
|`ReplyProtocol`、`AvailabilityBinding`、`SessionAvailability`、`_nativeCard`、`CardStateStore.ephemeral`、`scheduleStudyDraft`、`rescheduleTask`、`completedMinutes`|保留。历史空档与当前提案、复习计划、重开任务和纯内存筛选有不同的授权边界。|
|`session.dart` 的明文分支、v2 会话信封、`sanitizeSessionMessage`、`migrateLegacySessions`、`initializeMemoryDefaults`、旧字段缺省与图片引用|保留。老会话须迁移，引用正文需清理，旧设置缺键不能当作全新安装。|
|`memory_store.dart` 的明文、v1 无 AAD、v2、快照、墓碑、`reviewAfter`、`lastStatus`，`memory_model.dart` 的旧字段别名、`hasDefaultExpiry`、`memory_portability.dart`|保留。旧条目、导入、恢复与只读保护依赖版本边界。历史失效和删除保护不可移除。|
|`memory_filter.dart` 的 `computeMemoryTextHash` 与 `syncMemoryTextFingerprint`，`recallMemories` 旧签名，`memory_protocol.dart` 的解析、混合块清理与流式隐藏|保留。摘要算法不同，不能重写旧墓碑。旧签名有回归调用。记忆块与课程、考试混排时须保留业务数据。|
|`periodic_review.dart` 的直接调用路径与 `isRunning`，`memory_policy.dart` 的旧授权、embedding 字段、`needsPrompt/revokeOrigin/isDenied`|保留。旧授权需要反序列化，周期入口仍有原话审查与取消回归。未启用新的外部存储。|
|`ai_settings.dart` 分键、`auto`、32000 的旧默认与 `customLimit`，`ai_endpoint.dart` 型号初值、旧 `off`，`ModelAdapter` 画像和参数回退|保留。旧接口设置及服务商差异仍存在。拒绝字段和已核实窗口按模型隔离。|
|`agent.dart`、`completion.dart`、`agent_runtime.dart`、`web_search.dart` 中兼容 JSON/文本、非流式响应、增量摘要、受限重试、`risk`，MCP 旧协议选项|保留。多种网关和旧工具定义仍需解析，权限、时限和重试预算不能删。|
|`AgentRun.diagnostics`、`DecisionDiagnostics`、`GugaReplyAudit`、`GugaRenderProbe`、`runAgent.budgetOverride`、`calculationTools`|保留。调试摘要限长度与计数，交付审查实际使用离屏检查。预算注入与计算工具独立调用沿用已有接口，未按测试身份切换逻辑。|
|`ChatStorage/MemoryStore` 的 `root/keyProvider`、显式目录下缺少插件时的会话内存密钥、`AssistantPage` 的服务注入、`GugaActionCallbacks.onCopyOverride`|保留。隔离磁盘、平台密钥及剪贴板的边界可用真实宿主逻辑验证。默认应用目录不能用临时会话密钥回退。|
|`htmlPages`、`blackButton`、`mascot.dart` 的旧长按回调|保留。前两项在 M0 前已无正式引用，未发现与本次迁移的关联。后者仍支持旧交互，不在本单改变外观或手势。|
|`tool/eval_run.dart` 的 `v2` 占位、`--replay`、旧 CSV、旧汇总前缀补齐与 `_recoverOutcome`|保留。已有脚本、离线回放和中断续跑依赖。原重复 CSV 校验改为共用 `evalCases`。旧手写的 `_ask`、`_finish` 在线路径改用正式调度，替代覆盖见评测 10 项，保留离线本机交付。|

### 其他改动

- [eval_run.dart](../../tool/eval_run.dart)、[eval_csv.dart](../../tool/eval_csv.dart)、[eval_session.dart](../../tool/eval_session.dart)、[eval_worker_test.dart](../../tool/eval_worker_test.dart)、[eval_smoke_test.dart](../../tool/eval_smoke_test.dart) 只属于评测工具。应用没有引用它们。
- 新增 [公开夹具](../../test/fixtures/m4_archive.dart)、[迁移测试](../../test/ai_archive_roundtrip_test.dart)、[布局测试](../../test/ai_inline_formula_test.dart)、[清理与文档契约](../../test/ai_release_contract_test.dart)、[成本探针](../../test/benchmarks/m4_release.dart)。复用原 M2-B 回放测试及 23 份 JSONL。
- 更新架构、用户指南、索引与规范中的记录指向。新增评测说明、验收模板和本证据。M0 至 M3-B 六份旧工作单移到 [archive](README.md)，逐份标注归档并修正相对链接。计划、监督说明、M0 对照表、M1 至 M3-A 的既有证据同步更新指向，保留历史记录和现行判定边界。

## 2. S1–S6 与 S8 的测试和原始输出

### 先复现

先跑清理、文档、评测和离屏排版的测试，再改对应实现。以下是 `build/m4/s1-red.log`、`s4-red.log`、`s8-red.log` 的原始行。旧 CLI 对显式档位打印用法，缺省档位的请求也不含跨会话偏好。三组行内样本修复前都失败，块级对照通过。S2、S3、S5 保护已有行为，回归检测能力另见第 3 节。

```text
  Expected: empty
    Actual: [
              'lib\\ai_settings.dart loadAiEndpoint',
              'lib\\ai_settings.dart loadAiEndpoint',
              'lib\\features\\ai\\generative_ui\\lookup_anchor.dart mentionsLookup',
              'lib\\features\\ai\\generative_ui\\lookup_anchor.dart consistentWith',
              'lib\\features\\ai\\memory\\memory_protocol.dart memoryProtocolPrompt',
              'lib\\features\\ai\\memory\\memory_protocol.dart supportedByUser'
  PathNotFoundException: Cannot open file, path = 'docs/ai-4.1-acceptance-record.md' (OS Error: 系统找不到指定的文件。, errno = 2)
00:00 +1 -2: Some tests failed.
00:03 +0 -1: M4 S4 S5 CLI none 逐轮请求、换会话与记忆隔离 [E]
  用法 dart tool/eval_run.dart [--resume] [--concurrency N] [--model-timeout 秒] 输入.csv [v2 输出目录]
00:06 +0 -2: M4 S4 S5 CLI high 逐轮请求、换会话与记忆隔离 [E]
  用法 dart tool/eval_run.dart [--resume] [--concurrency N] [--model-timeout 秒] 输入.csv [v2 输出目录]
00:12 +0 -3: M4 S4 S5 CLI 默认 逐轮请求、换会话与记忆隔离 [E]
     Which: does not contain '我一直喜欢先看图再看文字说明'
00:13 +0 -3: Some tests failed.
Expected: be in range from 0.0 (inclusive) to 13.51104 (inclusive)
  Actual: <29.41104057220459>
00:00 +0 -1: M4 S8 列表项 行内公式和相邻文字同行，余文正常折行 [E]
Expected: be in range from 5.4778400000000005 (inclusive) to 19.52216 (inclusive)
  Actual: <40.90000057220459>
00:01 +0 -2: M4 S8 英文单位 行内公式和相邻文字同行，余文正常折行 [E]
Expected: be in range from 5.83336 (inclusive) to 19.16664 (inclusive)
  Actual: <39.80000019073486>
00:01 +0 -3: M4 S8 中文 行内公式和相邻文字同行，余文正常折行 [E]
00:01 +1 -3: Some tests failed.
```

### 迁移、回放与设置

- [历史夹具](../../test/fixtures/m4_archive.dart)直接用旧字段和独立的 AES-256-GCM 写入器构造密文，使用公开合成密钥。会话 v2 的 AAD 为 `guga-session-v2:early-01`，记忆 v1 不带 AAD。样本包含无版本内容、旧协议标记、正文和带引用的回复。旧图取自 [M2-B 公开归档](../../test/fixtures/replay_documents.json)，来源为 M0 以前的 `0482b7e`。未读取用户存档。
- [往返测试](../../test/ai_archive_roundtrip_test.dart)经 `ChatStorage.list → initializeMemoryDefaults → migrateLegacySessions → list`，实测扫描、迁移、失败为 1、1、0。用 `Answer`、`replayFigure`、`SvgDiagramCard` 和 `GugaCardRenderer` 离屏回放，确认 23 张图实际渲染、SVG 和清单内容出现，回放前后磁盘字节不变。随后 `saveWithSanitizer → list`，再次迁移为 0。逐条比较 52 条消息、顺序和会话字段。
- 会话允许的变化只有旧引用去掉 `memories[].text` 而保留编号和类别，主动保存刷新 `updated`，加密重写刷新随机数、密文和认证码。迁移时仍核对原时间。完整版沿用 `visibleReply`，本样本没有额外应隐藏的协议。比较解密节点时不依赖 JSON 键次序。
- `MemoryStore.loadDetailed → commitImported → loadDetailed` 用固定时点 `archiveDate + 10000` 毫秒。记忆升级到 v2 后补齐 `schemaVersion=2`、`type=user`、`path=user/preferences`、`scope=global`、`confidence=1.0`、`revision=1`。逐项核对旧偏好原文、来源、时间、置顶及墓碑的 `id/textHash/deletedAt`。缺省 `reviewAfter` 由墓碑补为 `archiveDate`，再读保持一致。
- S3 在真实文件目录和模拟系统安全存储上两次初始化、读写和重开。旧 `auto_memory` 为开、关、缺键分别保持原状，缺键时有效值为关。完整版另从 `AssistantPage` 核对引导读到的状态和仅新增的 `memory_guide_seen`。核对原授权、接口、模型、密钥占位值、思考档、48000 配置窗及 40000 有效窗、第二接口自定义 32000，允许首接口新增 `observations` 缓存。早期分键可写为 `ai.profiles`，重开后端点逐字段一致。没有调整既有的非自定义窗口规则。

### 定向测试

```powershell
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --concurrency=1 test/ai_release_contract_test.dart test/ai_inline_formula_test.dart test/ai_archive_roundtrip_test.dart test/guga_replay_pixels_test.dart
```

`targeted.log` 的测试名和结果，退出码 0。S8 在 400 逻辑像素宽下测量实际公式矩形和可选择正文的字形选择框。列表的冒号和 perpendicular、带单位公式两侧的英文、中文前后文都要求同行且横向不重叠，长句后段能折行。另测流式段落的 `RenderParagraph` 和独立居中的双美元公式。

```text
00:00 +0: E:/AI/guga-wt/m3/test/ai_release_contract_test.dart: M4 S1 退役的旧提示、补图判据和旧接口加载入口不再定义或调用
00:00 +1: E:/AI/guga-wt/m3/test/ai_release_contract_test.dart: M4 S5 应用不引用评测入口、变量或工具模块
00:00 +2: E:/AI/guga-wt/m3/test/ai_release_contract_test.dart: M4 S6 索引、文档相对链接和十维记录栏完整，独立验收栏目预留
00:01 +3: E:/AI/guga-wt/m3/test/ai_inline_formula_test.dart: M4 S8 列表项 行内公式和相邻文字同行，余文正常折行
00:02 +4: E:/AI/guga-wt/m3/test/ai_inline_formula_test.dart: M4 S8 英文单位 行内公式和相邻文字同行，余文正常折行
00:02 +5: E:/AI/guga-wt/m3/test/ai_inline_formula_test.dart: M4 S8 中文 行内公式和相邻文字同行，余文正常折行
00:02 +6: E:/AI/guga-wt/m3/test/ai_inline_formula_test.dart: M4 S8 流式段落与公式共享行框
00:02 +7: E:/AI/guga-wt/m3/test/ai_inline_formula_test.dart: M4 S8 块级公式保持独立居中
00:03 +8: E:/AI/guga-wt/m3/test/ai_archive_roundtrip_test.dart: M4 S2 旧加密会话迁移、23 张 JSONL 图、SVG 和业务卡回放再存取
00:05 +9: E:/AI/guga-wt/m3/test/ai_archive_roundtrip_test.dart: M4 S2 加密 v1 记忆、墓碑、遗忘边界升级为 v2 后逐节点一致
00:05 +10: E:/AI/guga-wt/m3/test/ai_archive_roundtrip_test.dart: M4 S3 对话页读取旧 autoMemory=true，引导落盘不改原值
00:06 +11: E:/AI/guga-wt/m3/test/ai_archive_roundtrip_test.dart: M4 S3 升级保留 autoMemory=true、授权、接口、模型与窗口
00:06 +12: E:/AI/guga-wt/m3/test/ai_archive_roundtrip_test.dart: M4 S3 对话页读取旧 autoMemory=false，引导落盘不改原值
00:06 +13: E:/AI/guga-wt/m3/test/ai_archive_roundtrip_test.dart: M4 S3 升级保留 autoMemory=false、授权、接口、模型与窗口
00:06 +14: E:/AI/guga-wt/m3/test/ai_archive_roundtrip_test.dart: M4 S3 对话页读取旧 autoMemory=null，引导落盘不改原值
00:07 +15: E:/AI/guga-wt/m3/test/ai_archive_roundtrip_test.dart: M4 S3 升级保留 autoMemory=null、授权、接口、模型与窗口
00:07 +16: E:/AI/guga-wt/m3/test/ai_archive_roundtrip_test.dart: M4 S3 早期分键接口加载、迁移到 profiles 并重开
00:07 +17: E:/AI/guga-wt/m3/test/guga_replay_pixels_test.dart: M2B S5 M0 全部旧消息在 320 宽逐图回放并记录像素摘要
00:09 +18: All tests passed!
```

### 像素核对

用同一个 [M2-B 像素测试](../../test/guga_replay_pixels_test.dart)在 M0 独立副本和工作树运行。按序号比较 `bench-m0.log` 与 `targeted.log` 中的宽高和像素 SHA-256，23/23 相同。下列原始行两侧共用。SVG 与清单另做类型、内容和存档断言，没有将它们计入 23 张图。

```text
Shell: M0 [0] Size(320.0, 428.1) SHA256 LlUQW+dJbaVc02X5kAGgtF89ZI1gw6diDBImm1yG2Jo=
Shell: M0 [1] Size(320.0, 417.0) SHA256 fpeGTExPojxCmSnxURtM55ZnTsvQhCgt6bjayOuq6pA=
Shell: M0 [2] Size(320.0, 417.0) SHA256 LmNNNB0kQVDFLmMoKkSL4/V58gbzqn29yoLJ9qoIDwM=
Shell: M0 [3] Size(320.0, 490.0) SHA256 sObHInstUMNeYjSGyAGwCdcipdivmvF+K7QZ8pDsUas=
Shell: M0 [4] Size(320.0, 417.0) SHA256 jtbV4YkKUyFSXliexJcu6q+vj8QkIs8xmoCNocHEdjY=
Shell: M0 [5] Size(320.0, 428.1) SHA256 KkQO3NBY3GiPcm8ehL7BPDo0iPy4QPtTE77VoXrYXWg=
Shell: M0 [6] Size(320.0, 490.0) SHA256 3iLWjZPPvOAZ2xmR0SXTBSUceNjMGddKSjpvhwAtu2k=
Shell: M0 [7] Size(320.0, 420.0) SHA256 uogShUElj/8NusOAIwE01pSJbkoI+332rdc0LvJ6Ksc=
Shell: M0 [8] Size(320.0, 560.0) SHA256 CH3X9FFDKdnoHn+OUiHQn/nxMOPBNXMUAv/8/kfAgm0=
Shell: M0 [9] Size(320.0, 487.0) SHA256 QP3E2S84tvFf48aFTEahWN4IvwGMiVzJGb1O79ZaAF0=
Shell: M0 [10] Size(320.0, 529.0) SHA256 gl7Jivoa1u4WfZzkd23gD1ZwVhvamPZkkso4O5+8bJM=
Shell: M0 [11] Size(320.0, 428.1) SHA256 neBSfLmHpxjTtVnU11rMkdQiTGfu6j855H1CHhhJKOQ=
Shell: M0 [12] Size(320.0, 428.1) SHA256 TTgNGcZ4qBY/xu6QOD+r3IgqZA8XIQr1zfK6PdBBXgs=
Shell: M0 [13] Size(320.0, 428.1) SHA256 KKz572MGkfXXPyZJEHpPagK6TauNOJPoU+1Teu58uFM=
Shell: M0 [14] Size(320.0, 428.1) SHA256 i0j/YKl5FkWBdpXmr1g3C452v+xdckhueAxJkwb71oc=
Shell: M0 [15] Size(320.0, 428.1) SHA256 CJeMUz8Hg2Hf5lDU10MD/fSMiyEyb1q/CeMXI5jT58E=
Shell: M0 [16] Size(320.0, 428.1) SHA256 4+JFjqd2CBhX4r/Sd+IVRpZuKzGHs0zfUoWwsxOUEBE=
Shell: M0 [17] Size(320.0, 428.1) SHA256 nIWPyrhHMoQPlAS9nGLTFM4u8qRV9DLRLymfhSRWxZc=
Shell: M0 [18] Size(320.0, 428.1) SHA256 mQfGOdFAVGeGFXz1qPoD93SEReHKakLKAMVJ60L2+Qg=
Shell: M0 [19] Size(320.0, 428.1) SHA256 lGTBvHOTh4dQ4cfW4jvow6upLVbamg/cvjQgaNN864M=
Shell: M0 [20] Size(320.0, 428.1) SHA256 gmrNGbdnoFqipIVbu6D0qpi7REmYuw3Fu2H/YPiMJdo=
Shell: M0 [21] Size(320.0, 428.1) SHA256 ys4jJRyWUeL1kXGUt57lKpley4DkO20CRHrYuKvEzO4=
Shell: M0 [22] Size(320.0, 428.1) SHA256 IMEIUIBQo+dV3cDgYfEMoi8TRJ3H0bEobP3BP6Tx7sk=
```

### 评测和应用隔离

```powershell
flutter test --no-pub --reporter expanded tool/eval_smoke_test.dart
```

`eval-final.log` 的测试名和结果，退出码 0。工具测试单独运行，不计入应用全量套件。

```text
00:00 +0: M4 S4 旧 CSV 同会话、多个换会话边界及无效配置
00:00 +1: M4 S4 S5 CLI none 逐轮请求、换会话与记忆隔离
00:06 +2: M4 S4 S5 CLI high 逐轮请求、换会话与记忆隔离
00:22 +3: M4 S4 S5 CLI 默认 逐轮请求、换会话与记忆隔离
00:29 +4: M1 S8 公开原文和独立失败样本的汇总与实际渲染一致
00:50 +5: 离线模拟异常不回显密钥，保留评测需要的状态和模型诊断
00:50 +6: 三进程分片、续跑、致命错误和评测超时
02:33 +7: 402 中止、500 继续、续跑仅重试未完成题并生成指标
02:54 +8: 离线重放逐图记录溢出首因，错误卡和正常图都生成截图
02:59 +9: 两条本地输入跑通命令行、多轮、错误卡与 PNG，拒绝旧生成入口
03:06 +10: All tests passed!
```

[CSV 契约及字段](../ai-evaluation.md)保留原四列，可追加“新会话”和“记忆”。同题沿用真实 `TurnInput.prepare → ChatDispatch.execute → TurnAnswer.finish`，换会话清空消息与图解状态。每题使用独立的临时加密记忆库，只有显式选择才授权该题的模拟用户。撤销可用性由密文副本上的实际 `undoChange` 验证，不影响后续轮次。

回环端点捕获实际请求。检查 `none` 时没有 `thinking` 和 `reasoning_effort`、`high` 和默认 `low` 的字段、同会话上下文、新会话只有系统消息和新问题、记忆命中和跨题隔离。核对 `metrics.md` 头部、逐轮汇总、回复、写入原文、引用、撤销、输入用量、首字、整轮与请求数。S5 另扫描 `lib/` 没有引用评测代码、环境变量和工具模块。S6 从计划提取十维，检查模板结构、索引和链接。

回环 `metrics.md` 原始行。接口固定上报 123 个输入 token。第一题第三轮已经换会话，第二题从独立空库开始。

```text
effort=none
|题号|尝试|会话|轮|状态|输入 Token（含估算）|首字 ms|整轮 ms|请求数|引用记忆数|可撤销|
|---|---:|---:|---:|---|---:|---:|---:|---:|---:|---|
|sample|1|1|1|completed|123|128|346|1|0|true|
|sample|1|1|2|completed|123|64|87|1|1|false|
|sample|1|2|3|completed|123|63|83|1|1|false|
|other|1|1|1|completed|123|10|11|1|0|false|
```

## 3. 检测力检查

在 `build/m4/isolate-{drop,auto,effort,formula}` 四份独立副本内分别只破坏一个行为。核对 `.dart_tool/package_config.json` 的项目根为副本的 `../`。每次运行后在 `finally` 中按原始字节还原并复算。原工作树没有写入故障代码。

```powershell
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --plain-name "M4 S2 旧加密会话" test/ai_archive_roundtrip_test.dart
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --plain-name "M4 S3 升级保留 autoMemory=false" test/ai_archive_roundtrip_test.dart
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --plain-name "M4 S4 S5 CLI none" tool/eval_smoke_test.dart
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --plain-name "M4 S8" test/ai_inline_formula_test.dart
```

|副本|故障|观察，均退出 1|
|---|---|---|
|drop|迁移读取后删除含 SVG 围栏的旧消息|预期 52，`Which: has length of <51>`|
|auto|对已有偏好强写新装默认值 true|`Which: at location ['auto_memory'] is <true> instead of <false>`|
|effort|向工作进程固定传 low，覆盖 CLI 的 none|`Expected: not contains 'thinking'`，实际出现 `thinking`、`reasoning_effort`|
|formula|还原到 HEAD 的旧公式构建器|列表、单位、中文及流式 4 项失败，块级 1 项仍通过|

校验范围为 `lib/`、`test/`、`tool/` 下所有 Dart 源文件、`test/fixtures/replay_documents.json` 与 `pubspec.lock`。按 Windows 相对路径排序，每项为正斜线相对路径、一个空格和文件原字节 SHA-256 十六进制串，用 LF 连接且无末尾换行，再取 UTF-8 的 SHA-256。工作树前后及四份还原副本一致。以下为 `mutations.log`，完整失败定位另见 `probe-*.log`。

```text
source before 1b4e8eb1ab9b261c4077280850a033fd64e6911e1ea501ff749c2ce5c4ed668b
drop file lib/features/ai/session.dart before e1d1006f065c1048e9fed3478abb1aa4b518e706b846e7b799686e9595b9ca67
mutant 33d5e81cd33db3406a3e64b57236ec213b50dbc725e545e902a1b64c13daec57
exit 1
 Expected: an object with length of <52>
  Actual: [
00:00 +0 -1: M4 S2 旧加密会话迁移、23 张 JSONL 图、SVG 和业务卡回放再存取 [E]
00:00 +0 -1: Some tests failed.
restored e1d1006f065c1048e9fed3478abb1aa4b518e706b846e7b799686e9595b9ca67 manifest 1b4e8eb1ab9b261c4077280850a033fd64e6911e1ea501ff749c2ce5c4ed668b
auto file lib/features/ai/session.dart before e1d1006f065c1048e9fed3478abb1aa4b518e706b846e7b799686e9595b9ca67
mutant b4e64afbf6548cb531af83056e610cc7a869fbfdc78cb40043a00cfb07348637
exit 1
 00:00 +0 -1: M4 S3 升级保留 autoMemory=false、授权、接口、模型与窗口 [E]
  Expected: {
    Actual: {
00:00 +0 -1: Some tests failed.
restored e1d1006f065c1048e9fed3478abb1aa4b518e706b846e7b799686e9595b9ca67 manifest 1b4e8eb1ab9b261c4077280850a033fd64e6911e1ea501ff749c2ce5c4ed668b
effort file tool/eval_run.dart before 7c6da67021632945353338dd36b8ce6f794deacf0a9ccf8f8c36bbf8212ce64f
mutant d21085e367b043fe1431f32e17f9c10b0ba7ddfa20808ac36f55827e3c9fc46a
exit 1
 00:06 +0 -1: M4 S4 S5 CLI none 逐轮请求、换会话与记忆隔离 [E]
  Expected: not contains 'thinking'
    Actual: _CompactKeysIterable<String>:[
00:07 +0 -1: Some tests failed.
restored 7c6da67021632945353338dd36b8ce6f794deacf0a9ccf8f8c36bbf8212ce64f manifest 1b4e8eb1ab9b261c4077280850a033fd64e6911e1ea501ff749c2ce5c4ed668b
formula file lib/features/ai/answer_format.dart before 9ed1dc40bf764d035de547d31d5aab63c0061c8e5605cc084c10a9c46d673507
mutant b397e2a1d5f0d5a428229f940cfd4475d8dce34f0197a49ba99f58b314293cd8
exit 1
 Expected: be in range from 0.0 (inclusive) to 13.51104 (inclusive)
  Actual: <29.41104057220459>
00:00 +0 -1: M4 S8 列表项 行内公式和相邻文字同行，余文正常折行 [E]
Expected: be in range from 5.4778400000000005 (inclusive) to 19.52216 (inclusive)
  Actual: <40.90000057220459>
00:00 +0 -2: M4 S8 英文单位 行内公式和相邻文字同行，余文正常折行 [E]
Expected: be in range from 5.83336 (inclusive) to 19.16664 (inclusive)
  Actual: <39.80000019073486>
00:01 +0 -3: M4 S8 中文 行内公式和相邻文字同行，余文正常折行 [E]
Expected: be in range from 5.4778400000000005 (inclusive) to 19.52216 (inclusive)
  Actual: <37.60000038146973>
00:01 +0 -4: M4 S8 流式段落与公式共享行框 [E]
00:01 +1 -4: Some tests failed.
restored 9ed1dc40bf764d035de547d31d5aab63c0061c8e5605cc084c10a9c46d673507 manifest 1b4e8eb1ab9b261c4077280850a033fd64e6911e1ea501ff749c2ce5c4ed668b
source after 1b4e8eb1ab9b261c4077280850a033fd64e6911e1ea501ff749c2ce5c4ed668b
```

## 4. S7 工程命令与两版构建

在 Windows 下使用同一份依赖和 Flutter 3.41.8（`02085feb3f5d8a8156e5e28512b9d99351d510c0`）、Dart 3.11.5。原 SDK 启动脚本在沙箱内等待缓存，`flutter --version` 沙箱外重试返回 `Rejected("approval request failed")`。本次把本机 SDK 复制到忽略目录 `build/m4/sdk`，用 `build/m4/bin` 调用同版 VM 和 Flutter 工具快照，避免改动系统缓存。原 Dart 启动器在旧 CLI 报错时给出 `-1073741816`，直接调用 VM 后可保留命令退出码。未更改分析规则、测试跳过条件、依赖锁定或正式签名配置。

|命令|M3-B 基线|本次原始结果行|退出码|
|---|---|---|---|
|`flutter analyze --no-pub`|未提供原始行|`No issues found! (ran in 37.2s)`|0|
|`flutter test --no-pub --reporter expanded`|1062 通过，2 跳过|`01:01 +1076 ~2: All tests passed!`|0|
|`flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded`|1183 通过|`01:33 +1200: All tests passed!`|0|

原日志为 `analyze.log`、`store.log`、`full.log`。商店版增加 14 项，即 3 项清理、隔离和文档检查，6 项存储与设置检查，5 项排版检查。完整版另有 3 项对话页引导，共增加 17 项。商店版无内置助手入口，原有 [联网调度与强制检索两项](../../test/ai_agent_runtime_test.dart) 仍按 `!aiBuiltinEnabled` 跳过。直接测试存储和渲染部件不表示商店版启用了内置助手。

### 正式构建阻断

[打包脚本](../../tool/build_editions.py) 在分版前统一校验公开更新配置。两条均退出 1。README 示例路径也不存在，显式提供该路径时退出 1。

```text
> python -B tool/build_editions.py --only store
完整版 release 需要 --update-config <公开更新配置.json>，不能发布未配置公钥的安装包
> python -B tool/build_editions.py --only full
完整版 release 需要 --update-config <公开更新配置.json>，不能发布未配置公钥的安装包
> python -B tool/build_editions.py --only full --update-config E:/private/guga-update-public.json
Update config file not found
```

另在 `build/m4/release` 独立副本使用 README 的商店版手动入口。指定本机 JDK 25.0.2 和 UTF-8 诊断输出，退出 1。Gradle Wrapper 在取得分发锁时被拒，尚未编译签名。沙箱外重试未获自动审批，返回 `Rejected("approval request failed")`，未提供更具体原因。

```text
> flutter build apk --release --no-pub --split-per-abi --target-platform android-arm64
Flutter assets will be downloaded from https://storage.flutter-io.cn. Make sure you trust this source!
Running Gradle task 'assembleRelease'...
Picked up JAVA_TOOL_OPTIONS: -Dstdout.encoding=UTF-8 -Dstderr.encoding=UTF-8
Exception in thread "main" java.io.FileNotFoundException: E:\Android\Gradle\wrapper\dists\gradle-8.14-all\c2qonpi39x1mddn7hk5gh9iqj\gradle-8.14-all.zip.lck (拒绝访问。)
	at java.base/java.io.RandomAccessFile.open0(Native Method)
	at java.base/java.io.RandomAccessFile.open(RandomAccessFile.java:338)
	at java.base/java.io.RandomAccessFile.<init>(RandomAccessFile.java:257)
	at java.base/java.io.RandomAccessFile.<init>(RandomAccessFile.java:211)
	at org.gradle.wrapper.ExclusiveFileAccessManager.access(ExclusiveFileAccessManager.java:49)
	at org.gradle.wrapper.Install.createDist(Install.java:48)
	at org.gradle.wrapper.WrapperExecutor.execute(WrapperExecutor.java:128)
	at org.gradle.wrapper.GradleWrapperMain.main(GradleWrapperMain.java:61)
Running Gradle task 'assembleRelease'...                           193ms
[!] Gradle threw an error while downloading artifacts from the network.
Retrying Gradle Build: #1, wait time: 100ms
Running Gradle task 'assembleRelease'...
Picked up JAVA_TOOL_OPTIONS: -Dstdout.encoding=UTF-8 -Dstderr.encoding=UTF-8
Exception in thread "main" java.io.FileNotFoundException: E:\Android\Gradle\wrapper\dists\gradle-8.14-all\c2qonpi39x1mddn7hk5gh9iqj\gradle-8.14-all.zip.lck (拒绝访问。)
	at java.base/java.io.RandomAccessFile.open0(Native Method)
	at java.base/java.io.RandomAccessFile.open(RandomAccessFile.java:338)
	at java.base/java.io.RandomAccessFile.<init>(RandomAccessFile.java:257)
	at java.base/java.io.RandomAccessFile.<init>(RandomAccessFile.java:211)
	at org.gradle.wrapper.ExclusiveFileAccessManager.access(ExclusiveFileAccessManager.java:49)
	at org.gradle.wrapper.Install.createDist(Install.java:48)
	at org.gradle.wrapper.WrapperExecutor.execute(WrapperExecutor.java:128)
	at org.gradle.wrapper.GradleWrapperMain.main(GradleWrapperMain.java:61)
Running Gradle task 'assembleRelease'...                           187ms
[!] Gradle threw an error while downloading artifacts from the network.
Gradle task assembleRelease failed with exit code 1
```

只核对 `android/key.properties` 是否存在，工作树中缺失。未读取签名密钥、修改签名配置或替换公开验签值。两版均无本次正式 APK。公开配置摘要、制品摘要、签名证书摘要和 APK 内容复核均无可记录对象。

## 5. 公开样本性能与成本

[测量代码](../../test/benchmarks/m4_release.dart)使用本机 HTTP 回环 SSE，题目“用滑块演示长方形面积怎样随宽度变化。”，固定返回一张可交互的宽度滑块图。完整版本、空白学期、无历史与记忆、32000 上下文预算、`low`、320 宽浅色渲染检查。每次实走 `runAgent` 和 `AgentReply.finalize`，检查交付内容、无送修、仅 1 个请求。

用 `git archive 67e6b227296f2bee6fcddb04883ab1e764d19197` 解到 `build/m4/m0`，放入相同的公开夹具、像素测试和测量代码。M0 副本中仅为旧版 `finalize` 的必填形参补 `privateInput: false`，不改两侧生产代码。同环境下运行以下命令，M0 在命令末尾另加 `test/guga_replay_pixels_test.dart`。两侧均退出 0。

```powershell
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --concurrency=1 test/benchmarks/m4_release.dart
```

|原始文件|SHA-256|
|---|---|
|`pubspec.lock`| `19c5ce1017ddedf10626b45b8b6cacc15e66731f4e14fd003c5e753fc90e696f` |
|`test/fixtures/replay_documents.json`| `57fb69311391a368ea52cbe18a156c5d03c0ee41924109437bab507dec82529f` |
|`test/fixtures/m4_archive.dart`| `eba96092c054e924d39fc6820cb89293e78119ee31b0493fa368696afb5a84bb` |

长度按 Dart UTF-16 代码单元、UTF-8 字节、`estimateTokens` 估算值列出。完整系统提示包含两处换行。整轮输入估算取实际请求的 `messages` 和 `tools` 的 JSON，另列预算账本，不混用两个计数。

|长度或用量|M0|本次工作树|变化|
|---|---:|---:|---:|
|L1 手册|7520 / 9792 / 3016|8474 / 11308 / 3536|+954 / +1516 / +520|
|L2 回答策略|50 / 150 / 63|285 / 825 / 342|+235 / +675 / +279|
|L3 其余系统上下文|1550 / 2380 / 803|1550 / 2380 / 803|0 / 0 / 0|
|系统总计|9122 / 12324 / 3882|10311 / 14515 / 4680|+1189 / +2191 / +798|
|请求输入估算 token|4966|5770|+804（约 16.2%）|
|本地预算预留 token|4962|5766|+804|
|模型请求数|1|1|0|

每侧预热 3 轮，再采样 15 轮。用 `Stopwatch` 计微秒，表中为各项独立中位数，不能把中位数相加。首字取首次发布非空正文。本地检查是 `finalize` 的协议、运行与离屏布局检查。整轮从启动到交付。旧库首次读取每次新建 `ChatStorage`，计目录、解密及解析 52 条消息，不含迁移、再存储和渲染。未清空操作系统磁盘缓存。

|本机耗时（毫秒）|M0|本次工作树|差值|
|---|---:|---:|---:|
|首字|8.933|8.575|−0.358|
|本地交付检查|9.038|26.189|+17.151|
|整轮|18.395|34.971|+16.576|
|旧库首次读取|6.956|6.324|−0.632|

本样本的输入增加集中在 L1、L2。请求数相同，本地检查和整轮耗时上升。两端之间包含 M1–M3 的变更，单次对照不能拆分各次提交的影响。回环没有厂商计费、真实推理或公网延迟，不能将估算值折算为实付金额。小幅耗时差异应结合下列样本波动看待。

M0，`bench-m0.log`

```text
Shell: L1 chars=7520 bytes=9792 estimate=3016
Shell: L2 chars=50 bytes=150 estimate=63
Shell: L3 chars=1550 bytes=2380 estimate=803
Shell: system chars=9122 bytes=12324 estimate=3882
Shell: input estimate=4966 reserved=4962 requests=1
Shell: first medianUs=8933 samplesUs=[11113, 10043, 9970, 8827, 10585, 8933, 9367, 8033, 16011, 7942, 6633, 8215, 7478, 8559, 8955]
Shell: check medianUs=9038 samplesUs=[11222, 10136, 8078, 8543, 9283, 9040, 9038, 8820, 16819, 9037, 8278, 8760, 9831, 9851, 8902]
Shell: total medianUs=18395 samplesUs=[22880, 20618, 18462, 17733, 20362, 18395, 18808, 17163, 33166, 17360, 15439, 17319, 18172, 18940, 18245]
Shell: load medianUs=6956 samplesUs=[6047, 8446, 6680, 9789, 8910, 10615, 8450, 7737, 6956, 5603, 5636, 9996, 6678, 6604, 6873]
```

本次，`bench-m4.log`

```text
Shell: L1 chars=8474 bytes=11308 estimate=3536
Shell: L2 chars=285 bytes=825 estimate=342
Shell: L3 chars=1550 bytes=2380 estimate=803
Shell: system chars=10311 bytes=14515 estimate=4680
Shell: input estimate=5770 reserved=5766 requests=1
Shell: first medianUs=8575 samplesUs=[10734, 9517, 9642, 55417, 8499, 7279, 8590, 10458, 8575, 7172, 7939, 7793, 6849, 6971, 8629]
Shell: check medianUs=26189 samplesUs=[25309, 23951, 50045, 42308, 26352, 24852, 28752, 37187, 23493, 29077, 20498, 26903, 22526, 26189, 19078]
Shell: total medianUs=34971 samplesUs=[36460, 33910, 60043, 98565, 35279, 32414, 38378, 47986, 32425, 36519, 28763, 34971, 29691, 33561, 27980]
Shell: load medianUs=6324 samplesUs=[6772, 6324, 6125, 7571, 5716, 9276, 5221, 7691, 7247, 6154, 6932, 7751, 5165, 5603, 5021]
```

### 复核资料

随工作区交接的 `build/m4/engineering-logs.zip` 含 21 份测试、构建、检测力和性能日志，以及 `none`、`high` 与默认档位各自的回环 `metrics.md`、`summary.csv` 和 `turns.csv`。压缩包内附 `SHA256SUMS.txt`，包本身的 SHA-256 为 `eb1ea7b9687d42aced8300b14c22137d082d420d466fedd85fcf3069cc789bbb`。这些文件保留在忽略目录。提交后仍可从本文核对原始结果行和命令。

另核对本次变动的 20 份文档，314 个本地链接的目标均存在，六份归档在首行附归档说明。十维矩阵的 30 个独立验收单元格为空。文档复测 `flutter test --no-pub --reporter expanded test/ai_release_contract_test.dart` 返回 `00:00 +3: All tests passed!`。

## 6. 未解决与未验证项

- S7 仍缺商店版和完整版正式签名构建，阻断点与原始错误见第 4 节。候选提交、公开配置与发布制品尚未冻结，不能据此签核实现完成或发布。
- 本机只覆盖公开回归、离屏布局、合成存档、回环端点和源码引用检查。没有实测厂商吞吐、计费、实际模型回退和用户设备上的系统安全存储。工具的离线重放无可用的在线逐轮统计。商店版的内置对话入口与引导不适用。
- [验收记录](ai-4.1-acceptance-record.md)中监督方填写栏留空。多模型盲测、20–30 条中文自然对话、真机端到端和安全对抗属于独立验收范围。
- 待提交改动留在工作区。临时 SDK、副本与原始日志在忽略目录 `build/m4/`，公开 CLI 测试输出在 `build/lang-smoke/`。没有使用仓库外私有评测集。
