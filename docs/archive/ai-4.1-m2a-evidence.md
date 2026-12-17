# M2A-适配-001 交付证据

2026-12-17 · [正式工作单](ai-4.1-m2a-workorder.md) · 分支 `ai41/m2` · 代码基线 `2253961` · 首次交付前 HEAD `8a98520`。两者的差异仅为文档。第 2 至 5 节保留首次交付数据。基于 `a361c24` 的推理进度修正与复测见[返工 1](#返工-1)。真实模型与阶段验收见第 6 节。

## 1. 改动与机制

|目录|文件与职责|
|---|---|
|`lib/`|`ai_settings.dart` 保存观测、显示窗口、用户主动复核。`ai_endpoint.dart`、`ai_import.dart` 接入非流式请求。|
|`lib/features/ai/`|新增 [model_adapter.dart](../../lib/features/ai/model_adapter.dart) 记录反馈、分配步数与输出，新增 [model_exchange.dart](../../lib/features/ai/model_exchange.dart) 管连接和收包。`agent.dart`、`agent_runtime.dart`、`agent_budget.dart`、`agent_run.dart`、`completion.dart`、`web_search.dart` 负责组包、工具结果、预算、过程和流解析。|
|`lib/features/ai/`|`chat_turn.dart`、`chat_dispatch.dart`、`assistant.dart`、`turn_answer.dart` 负责正式发送、停止快照和存档。`task_settings.dart` 复用有效窗口计算。|
|`lib/features/ai/` 子目录|`generative_ui/lang/handbook.dart` 分层，`generative_ui/lang/repair.dart` 统计实际送修图数，`security/repair_privacy.dart` 核对修订信封，`memory/periodic_review.dart` 接入本轮适配与预算。|
|`test/`|`ai_lesson_test.dart` 挂载新增的 [ai_model_flows.dart](../../test/ai_model_flows.dart)。`ai_chat_flows.dart` 扩展正式入口和缩窗断言，`guga_lang_prompt_test.dart` 检查分档后的实际请求。|
|`tool/`|`eval_worker_test.dart` 接入适配和新计数，`eval_smoke_test.dart` 覆盖一轮修两张与旧表口径。|
|`docs/`|[架构和时限依据](../ai-architecture.md#m2-a-模型适配)、[任务预算](../ai-acceptance.md#2-任务预算)、本记录。|

### 画像与观测

正式会话在 `ChatTurn.start` 取得适配器。初值沿用现有配置和 `effortOptions`，未新增品牌规则。按标准化聊天 URL（含网关路径）和完整模型 ID 计算 SHA-256 索引。沿用系统安全存储 `ai.profiles`，每个接口项下的 `observations` 最多 32 个记录。只存兼容性布尔值、工具尝试和成功数、报告与核实窗口、首字与整轮毫秒统计。密钥、原文、错误内容、会话和工具数据都不写入画像。删除随接口设置，课表导出不携带。评测只用进程内统计。

发请求时写实际思考字段与来源。成功或明确拒绝只反馈到对应字段，鉴权和限流不推断能力。过程列表和运行指标分别记录原因与计数。工具必须实际取得可用结果才计成功。仍有效的轮次结束时异步合并观测，耗时只采样成功轮，首次取实测值，之后新值占 25%。手动测试连接可复核思考参数。用户核对过的窗口跟随任务设置。实际取配置与核实值的较小者，未核实时最多 32K。模型自报仅供参考，服务端报小只在当轮缩窗。

评测进程按应用设置的默认值从 `low` 起步，仍经过现有初始选项筛选和接口反馈。M1 评测传入空档位，对部分未知模型可能没有发送思考参数。真实质量对照时应同时核对实际思考参数和预算。

### 四个截止点

|阶段|M2-A|相对 M1 与选值依据|
|---|---|---|
|连接|15 秒|沿用客户端上限，单独告知连接超时。|
|首字|150 秒|比原 120 秒多 30 秒。写出请求起等到首个有效输出，收到响应头不重启。正文、工具调用、推理内容或摘要任一有新增字符即进入空闲计时。历史 120.9 / 122.0 秒超时，真机 84.7 秒首字、103.8 秒完成。按 135 秒目标留出 15 秒余量。|
|流式空闲|45 秒|比原 120 秒少 75 秒。真机首字至完成约 19.1 秒，初值给出两倍以上间隔。每段有效输出重新计时，单独的推理或摘要增量也有效。心跳、注释、空增量和纯角色帧不续时。|
|整轮|180 秒|硬上限不变，工具、批准、压缩、修订、重试共用，恢复扣已用时间。|

各时限取先到者。主聊和一次修订共用分级策略，修图原本单独等待响应头 45 秒，改成含头的首字 150 秒，单看该环节最多增加 105 秒。非流式请求以完整正文为准。超时取消预算并走原停止路径，停调度、撤回未交付写入、保留可见原因，流解析先检查有效性。主动连接测试仍限 5 秒，网页检索等外部工具沿用各自限制。

## 2. S1–S8 原始输出

先在 M1 代码上运行第一批兼容旧接口的新测试，再改实现。以下从 `red-check.log` 按原序摘取断言和结尾，省略堆栈与无关日志。旧版两轮前缀一致的正向约束已能通过。S8 负责保持 M1 交付检查，未将它算作旧版故障。

```text
Expected: null
  Actual: TimeoutException:<TimeoutException after 0:02:00.000000: No stream event>
00:00 +0 -1: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 首字 125 秒，持续输出跨过 150 秒仍完整交付 [E]
Expected: contains '连接'
  Actual: 'null'
   Which: does not contain '连接'
00:00 +0 -2: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 连接 超时取消，心跳与迟到片不续命、不写入 [E]
Expected: contains '首字'
  Actual: 'TimeoutException after 0:02:00.000000: No stream event'
   Which: does not contain '首字'
00:00 +0 -3: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 首字 超时取消，心跳与迟到片不续命、不写入 [E]
Expected: contains '流式空闲'
  Actual: 'null'
   Which: does not contain '流式空闲'
00:00 +0 -4: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 流式空闲 超时取消，心跳与迟到片不续命、不写入 [E]
Expected: contains '任务'
  Actual: 'null'
   Which: does not contain '任务'
00:00 +0 -5: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 任务 超时取消，心跳与迟到片不续命、不写入 [E]
00:00 +0 -6: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S3 拒绝 effort、stream_options、max_tokens 和工具逐次记账 [E]
  Expected: contains '接口拒绝 reasoning_effort'
    Actual: ''
     Which: does not contain '接口拒绝 reasoning_effort'
00:00 +0 -7: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S3 费用硬上限不因兼容重试释放，不能撤掉硬输出限制 [E]
  Expected: <1>
    Actual: <null>
Expected: <32000>
  Actual: <258000>
00:01 +0 -8: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S4 设置同时显示配置上限、生效窗口与核实来源 [E]
00:01 +1 -9: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S6 回答策略涵盖结构选择和首帧核对 [E]
  Expected: contains '难点'
    Actual: '按问题自行决定回答深度。只给知识点名称时，按入门水平完整讲解。话题切换时，不沿用上一轮的篇幅和格式。'
     Which: does not contain '难点'
00:01 +1 -10: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A 动态输出和步数仅依赖明确形式与工具，普通轮一次完成 [E]
  Expected: <Instance of 'int'>
    Actual: <null>
     Which: is not an instance of 'int'
Expected: ['low', null, null]
  Actual: MappedListIterable<_Request, dynamic>:['low', null, 'low']
   Which: at location [2] is 'low' instead of <null>
00:02 +1 -11: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S2 S7 未知模型拒绝后跨轮、重载不重探，保留手册和工具 [E]
Expected: exactly one matching candidate
  Actual: _TextContainingWidgetFinder:<Found 0 widgets with text containing reasoning_effort=low:
   Which: means none were found but one was expected
00:03 +1 -12: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S3 正式过程面板可展开查看实际参数和降级原因 [E]
Expected: <1>
  Actual: <null>
00:03 +1 -13: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S3 服务端明确返回更低上限时只在本轮局部缩窗，真实计数并保留全部原文 [E]
00:04 +1 -14: E:/AI/guga-wt/m2/test/guga_lang_prompt_test.dart: M2A S6 窗口逐级缩小时保留工具、记忆确认、联网规则和业务协议 [E]
  上下文过长，请缩短本轮输入或调整上下文设置
00:04 +1 -14: Some tests failed.
```

`red-metrics.log` 的旧汇总无法区分轮和张。

```text
00:06 +0 -1: M1 S8 公开原文和独立失败样本的汇总与实际渲染一致 [E]
  Expected: contains '修复触发次数：3 轮'
              '- 修复触发次数：3\n'
              '- 修复成功次数：1\n'
     Which: does not contain '修复触发次数：3 轮'
00:06 +0 -1: Some tests failed.
```

新测试中输出比较统一给五种输入配置同一 20000 Token 宿主上限，以便检查实际 `max_tokens`。另测未设硬上限的普通问答只预留额度、不新增参数探测。扩展原缩窗用例时保留下一轮恢复全部原文的断言。没有删除测试或放松原有断言。

### 正式路径与回归

S1 在虚拟时钟推进连接、响应头、流式和任务时间，另用正式页面验迟到隔离。S2/S4 重载安全存储、切换接口与模型，并读取设置页。S3 同时核对 HTTP、指标、预算和实际展开的过程面板。S5 取两份请求体的首条系统消息，按 UTF-8 比较到 L2 之前的全部字节，还分别比对静态手册和换行。两次会话、问题、记忆授权和工具不同。S6 对比工具清单与保留协议。S7 在未知模型、拒参和工具失败后检查手册及工具。下列 `M1 S…` 为本单 S8 的原回归，其中含最终渲染、隐私、修订额度及停止。

```powershell
flutter test --no-pub --reporter expanded --dart-define=GUGA_EDITION=full --concurrency=1 test/ai_lesson_test.dart test/guga_lang_prompt_test.dart test/guga_lang_repair_test.dart --name 'M1 S|M2A|S2 授权轮实际请求|手册组件与登记'
```

`proof.log` 的测试名与结果行如下。为避免 Windows 批处理解析过滤器中的竖线，实际用同一 SDK 的 `flutter_tools.snapshot` 传入上述测试参数。

```text
00:00 +0: loading E:/AI/guga-wt/m2/test/ai_lesson_test.dart
00:00 +0: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 首字 125 秒，持续输出跨过 150 秒仍完整交付
00:00 +1: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 等响应头 125 秒后仅剩 25 秒首字预算
00:00 +2: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 S3 重试不重启整轮截止时间
00:00 +3: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 连接 超时取消，心跳与迟到片不续命、不写入
00:00 +4: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 首字 超时取消，心跳与迟到片不续命、不写入
00:00 +5: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 流式空闲 超时取消，心跳与迟到片不续命、不写入
00:00 +6: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 任务 超时取消，心跳与迟到片不续命、不写入
00:00 +7: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S3 拒绝 effort、stream_options、max_tokens 和工具逐次记账
00:00 +8: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S2 S4 重载隔离网关路径与模型，连接复核可推翻旧拒绝，清空不复活
00:00 +9: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S2 S3 thinking 独立降级，鉴权与限流不重试、不写能力
00:00 +10: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S3 费用硬上限不因兼容重试释放，不能撤掉硬输出限制
00:00 +11: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S4 设置同时显示配置上限、生效窗口与核实来源
00:01 +12: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S5 S7 未知模型两轮实际 L1 字节稳定，L3 随记忆授权变化
00:01 +13: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S6 回答策略涵盖结构选择和首帧核对
00:01 +14: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A 动态输出和步数仅依赖明确形式与工具，普通轮一次完成
00:01 +15: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 正式停止快照保留首字前卡死原因，迟到回复不能进入下一轮
00:02 +16: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S1 正式停止快照保留中途断流原因，迟到回复不能进入下一轮
00:02 +17: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S2 S7 工具失败与成功分别观测，下一轮仍获全量能力
00:03 +18: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S2 S8 已拒绝的思考字段不进入一次性修图信封
00:03 +19: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S2 S7 未知模型拒绝后跨轮、重载不重探，保留手册和工具
00:04 +20: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S3 正式过程面板可展开查看实际参数和降级原因
00:04 +21: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M1 S1 S8 公开原文经正式入口拒绝空修订，保留数据和失败卡
00:04 +22: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M1 S2 S8 兼容重试同账，多图只修订一次，逐个验证数据和交互
00:05 +23: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M1 S3 四类正常回答逐轮只发一次，保存原文不变
00:06 +24: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M1 S4 S9 同会话已授权记忆可修，修订不能执行卡片或重复落盘
00:06 +25: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M1 S4 图内未授权个人数据不外发，过程说明隐私降级
00:06 +26: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M1 S5 流中断 区分正文截断和图解截断
00:07 +27: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M1 S5 输出上限 区分正文截断和图解截断
00:07 +28: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M1 S9 计算工具只执行一次，修订回包的工具调用不执行也不发起批准
00:07 +29: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M1 S9 停止后迟到的修订不能写入下一轮
00:08 +30: E:/AI/guga-wt/m2/test/ai_lesson_test.dart: M2A S3 服务端明确返回更低上限时只在本轮局部缩窗，真实计数并保留全部原文
00:08 +31: loading E:/AI/guga-wt/m2/test/guga_lang_prompt_test.dart
00:09 +31: E:/AI/guga-wt/m2/test/guga_lang_prompt_test.dart: M2A S6 窗口逐级缩小时保留工具、记忆确认、联网规则和业务协议
00:09 +32: E:/AI/guga-wt/m2/test/guga_lang_prompt_test.dart: S2 授权轮实际请求同时含计划、空档和课表考试格式，拒绝轮不注入
00:09 +33: E:/AI/guga-wt/m2/test/guga_lang_prompt_test.dart: 手册组件与登记属性一致，兼容标签保留解析，四个示例可运行
00:09 +34: loading E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart
00:10 +34: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S4 完整序列化信封逐字段拒绝越权，已授权记忆允许原接收方处理
00:10 +35: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S2 同轮修订额度在恢复后仍受请求、Token 和费用预算约束
00:10 +36: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S1 空展开独立于正文和声明语法，候选也必须有可见节点
00:10 +37: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S1 S2 明确承诺的交互不能以静态候选记成功，控件按图号核对
00:10 +38: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S2 两张独立坏图共用一份请求，修订无工具或其他副作用入口
00:10 +39: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S2 S9 修订不替换数值字面量、不引入本机数据组件
00:10 +40: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S1 S2 语法中断前的数据与交互不能被静态文字替换
00:11 +41: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S1 只标注缺失的图号、控件和状态，跳过代码和有效引用
00:11 +42: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S2 不采纳只删控件、改数据、改单位或注入业务协议的修订
00:11 +43: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S3 事实、简短、纯文字和正常图解不修订不重写
00:11 +44: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S5 边界明确的未闭合围栏可在线修复，失败无源码
00:11 +45: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S6 重置、分步、隐藏分支、间接依赖与未驱动控件完整保留
00:11 +46: E:/AI/guga-wt/m2/test/guga_lang_repair_test.dart: M1 S7 离屏检查初态、滑块端点、中点和连续按钮的布局及 viewBox
00:11 +47: All tests passed!
```

## 3. 独立副本检测力

在系统临时目录、工作区之外建立一份正确对照和四份相互独立的副本。对照运行完整版 `test/ai_lesson_test.dart --plain-name M2A`。四个副本分别只改一个行为，各自运行命中的测试。每次先对比原始文件，执行后按字节恢复、复核副本与工作区，最后移除临时目录。

1. 把首字等待改成固定 120 秒总超时，禁止流进度续期。慢首字测试在 120 秒失败。
2. 忽略拒绝，不记不支持。跨轮测试看到了重复的 `low`。
3. 在 L1 前插入当前微秒时间戳。UTF-8 第一个字节已变化。
4. 保留降级指标，仅删去降级原因的活动事件。正式过程面板找不到原因。

`checksums.log` 记录如下。汇总 SHA-256 覆盖 `lib`、`test`、`tool` 下所有普通文件。每行按相对路径（斜杠分隔）、两个空格、原始文件 SHA-256 小写十六进制和 LF 拼接，按整行排序后取 UTF-8 的 SHA-256。

```text
workspace before 311 2ad10abbc51f96d872b9da13ad2c463a15cedd91492d7ab0c4c43b3e44f2b4b0
control exit=0
00:05 +22: All tests passed!
timeout mutated 311 40bf990e1c5a61a887a046c9b3a939373061271138dbdc5926ffdfbe9e141e45
timeout exit=1
Expected: null
  Actual: AiEndpointException:<模型总时限超时（120 秒），已停止后续请求>
00:00 +0 -1: M2A S1 首字 125 秒，持续输出跨过 150 秒仍完整交付 [E]
00:00 +0 -1: Some tests failed.
timeout restored 311 2ad10abbc51f96d872b9da13ad2c463a15cedd91492d7ab0c4c43b3e44f2b4b0
rejection mutated 311 65424efcfbf538ec2f95eb3fc76a934db3dd8bef0a5e035815334a147a044808
rejection exit=1
Expected: ['low', null, null]
  Actual: MappedListIterable<_Request, dynamic>:['low', 'low', 'low']
   Which: at location [1] is 'low' instead of <null>
00:01 +0 -1: M2A S2 S7 未知模型拒绝后跨轮、重载不重探，保留手册和工具 [E]
00:01 +0 -1: Some tests failed.
rejection restored 311 2ad10abbc51f96d872b9da13ad2c463a15cedd91492d7ab0c4c43b3e44f2b4b0
timestamp mutated 311 debccc9554ae80df57cc82c6fa19f1360c058b4c778c44bc9e0b5cd6525e289b
timestamp exit=1
00:00 +0 -1: M2A S5 S7 未知模型两轮实际 L1 字节稳定，L3 随记忆授权变化 [E]
  Expected: [
    Actual: [
     Which: at location [0] is <49> instead of <35>
00:00 +0 -1: Some tests failed.
timestamp restored 311 2ad10abbc51f96d872b9da13ad2c463a15cedd91492d7ab0c4c43b3e44f2b4b0
panel mutated 311 c1ddf00a33cfdebe9e969f37031528abb28d5135ce8912229e3a21d45ab873b5
panel exit=1
Expected: exactly one matching candidate
  Actual: _TextContainingWidgetFinder:<Found 0 widgets with text containing 接口拒绝 reasoning_effort:
   Which: means none were found but one was expected
00:01 +0 -1: M2A S3 正式过程面板可展开查看实际参数和降级原因 [E]
00:01 +0 -1: Some tests failed.
panel restored 311 2ad10abbc51f96d872b9da13ad2c463a15cedd91492d7ab0c4c43b3e44f2b4b0
workspace after 311 2ad10abbc51f96d872b9da13ad2c463a15cedd91492d7ab0c4c43b3e44f2b4b0
temporary root removed True
```

## 4. S9 工程命令和 S10 评测统计

使用已装依赖。共享 SDK 的启动锁在沙箱内不可写，按 M1 方式把同版缓存和工具复制到忽略目录 `build/m2a/sdk`，以该 SDK 的 Dart VM 和 `flutter_tools.snapshot --no-version-check` 运行。以下保留原始结果行，三条命令退出码均为 0。对应本机日志为 `build/m2a/analyze.log`、`store.log`、`full2.log`。PowerShell 对 Flutter 镜像来源提示的 stderr 包装未摘录。

```text
flutter analyze --no-pub
No issues found! (ran in 42.6s)

flutter test --no-pub --reporter expanded
00:54 +897 ~2: All tests passed!

flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
01:10 +996: All tests passed!
```

|口径|M1|M2-A|变化|
|---|---|---|---|
|商店版|881 通过，2 跳过|897 通过，2 跳过|增加 16 项通过|
|完整版|974 通过|996 通过|增加 22 项通过|

无减少项，无新增跳过。第 2 节定向回归为全量中的子集。另跑工具测试，以下摘自 `eval1.log`。

```text
flutter test --no-pub --reporter expanded tool/eval_smoke_test.dart
00:00 +0: loading E:/AI/guga-wt/m2/tool/eval_smoke_test.dart
00:00 +0: M1 S8 公开原文和独立失败样本的汇总与实际渲染一致
Shell: - 首次应出图率：未提供 expect_visual
Shell: - 渲染成功率（修复前）：0.0%（0/2）
Shell: - 渲染成功率（最终）：100.0%（2/2）
Shell: - 误出图率：未提供 expect_visual
Shell: - 控件驱动可见输出：无可计算数据（0/0）
Shell: - 修复触发次数：1 轮
Shell: - 修复成功次数：1 轮（至少一张修复并复渲染成功）
Shell: - 送修图数：2 张
Shell: - 修复成功图数：2 张
Shell: - 安全降级次数：0 项（含无对应图解的引导）
Shell: - 仍然失败次数：0 项
Shell: - 静态状态警告数：0 条
Shell: - 未知属性警告数：0 条
Shell: - 超过 2 分钟的题数：0 题
00:20 +1: 离线模拟异常不回显密钥，保留评测需要的状态和模型诊断
00:20 +2: 三进程分片、续跑、致命错误和评测超时
02:07 +3: 402 中止、500 继续、续跑仅重试未完成题并生成指标
02:34 +4: 离线重放逐图记录溢出首因，错误卡和正常图都生成截图
02:40 +5: 两条本地输入跑通命令行、多轮、错误卡与 PNG，拒绝旧生成入口
02:48 +6: All tests passed!
```

每题只取最后一轮。触发和至少一张修订后复渲染成功分别按轮计。CSV 追加 `attemptedFigures`，配合 `repairedFigures` 分列张数。旧表缺失目标张数时单列缺失轮数。安全降级和仍失败按项，以容纳没有对应图的正文引导。静态状态和属性警告按条，耗时超过两分钟按题。

## 5. 提示、请求和开销

同一公开授权用例，先取 `prompt-before.log` 的 M1 输出，再取 `proof.log`。字符为 Dart 字符串长度，Token 使用项目 `estimateTokens`，未取得服务商实际账单。

```text
Shell: S2 首轮系统提示 9426 字符，估算 4198 token
Shell: 手册 7520 字符，估算 3016 token
Shell: S2 首轮系统提示 9661 字符，估算 4477 token
Shell: 手册 7520 字符，估算 3016 token
```

完整首轮增加 235 字符，估算多 279 Token。静态手册未增加。新增 L2 说明单知识点的讲解结构、选择文字或图解的条件、首帧和读数核对，避免装饰内容。动态授权、日期和个性化数据放在 L3。下列记录来自同一用例改变窗口，依次是完整、去示例、精简说明。三档授权工具列表相同，各发 1 次。

```text
[GugaDecision] {"skill":"free","newTopic":false,"systemChars":9661,"messagesChars":10109,"schemasChars":4646,"repairChars":0,"calls":1,"status":"completed"}
[GugaDecision] {"skill":"free","newTopic":false,"systemChars":7575,"messagesChars":7886,"schemasChars":4646,"repairChars":0,"calls":1,"status":"completed"}
[GugaDecision] {"skill":"free","newTopic":false,"systemChars":3019,"messagesChars":3233,"schemasChars":4646,"repairChars":0,"calls":1,"status":"completed"}
```

- M1 四类正常回答仍为每轮 1 次、修订 0 次。没有分类、预检或逐轮模型复核请求。未知模型首次明确拒绝思考字段时为 2 次，下一轮 1 次，两轮合计 3 次。一次只明确拒绝一个可选字段时，每次兼容重试各增加 1 次。工具和缩窗只在本轮退让。首次复杂输出可能遇到额外一次可选 `max_tokens` 拒绝。强制硬限不能撤销。
- 原固定预留 4096 Token，调度按技能上限 5 或 6 步。现普通 4096，代码和交互 8192，多步研究 6144。无工具 1 步，普通起始 3 步，代码或交互 4 步，研究按技能上限，实际已有多类结果或联网才可升至上限。事后输出预留随工具轮调整。所有分配取窗口和剩余预算允许的值。整轮仍最多 9 次模型请求、24 次工具尝试、3 次搜索、2 次读页、1 次图解修订。重试保留已占额度，测试中的两次输出限额依次为 2000 和 1000。
- 固定额外等待 0 秒。增加每轮的字段筛选、哈希与计数，流式进度续计时，正式聊天结束后异步合并写回一次画像。窗口不足时最多尝试两次手册降载。没有增加 SDK 依赖或外部存储。按 Git 行数含新增文件，`lib` 20 文件 +905/−287 行，`test` 4 文件 +683/−5 行，`tool` 2 文件 +62/−15 行。行数包括修改和格式调整。

## 6. 限制与未验证项

- 实测边界为本机公开测试、虚拟时钟、模拟回包、Widget 与离屏渲染。未读取测试密钥，未调用真实模型，未访问或创建仓库外私有评测集。真机慢回复、过程面板实发参数、服务端前缀缓存命中、真实耗时费用及同模型同预算下的未公开质量对照均未验证。阶段验收由监督方判定。
- 接受请求只能证明字段未被显式拒绝。上游是否静默忽略参数、是否在客户端停止后仍处理请求无法从回包确认。历史一次耗时仅用于选择初值。首个有效输出太晚、输出间隔过长或前置步骤耗尽预算仍会超时。
- 同一手册档位 L1 保持一致，窗口迫使切换档位时前缀内容会改变。连核心协议和必要输入都放不下时明确报错。未设宿主硬上限、尚未观测到 `max_tokens` 支持的普通请求只在本机预留，实际长度由接口决定。
- 未实现 M2-B 的高层组件、工具协同或 M3 的记忆改造。未改 Git 配置，未提交、未推送。
- 首次交付时，检测力检查的临时副本均已清除。测试用 SDK 副本的清理请求被自动审批拒绝，返回 `approval request failed`，没有提供进一步原因。SDK 副本由监督方管理，位于 Git 忽略的 `build/m2a/sdk`，不进入代码差异。

## 返工 1

基线 `a361c24`。修改 [completion.dart](../../lib/features/ai/completion.dart)、[model_exchange.dart](../../lib/features/ai/model_exchange.dart)、[ai_model_flows.dart](../../test/ai_model_flows.dart)、[架构说明](../ai-architecture.md#四种等待上限) 和本记录。未修改请求、费用或任务预算。

### 进度判断

原先 `readCompletion` 只检查正文和工具片段。现在对比事件解析前后的正文、工具片段、推理内容和推理摘要累计长度。即使页面优先显示摘要，仍会检查推理内容的增长。`reasoning_content` 为空时仍读取 `reasoning`。拼接 `reasoning_summary` 前过滤空摘要项，避免把分隔换行误计为进度。新增字符才触发 `ModelExchange.progress`，首次切换到 45 秒空闲计时，以后重置空闲计时。额外判断只读取字符串长度，没有新增请求或固定等待。

连续推理可以跨过第 150 秒，过程面板的「首次显示正文」仍按正文统计。180 秒整轮截止时间与费用额度不会因推理重启。超时仍进入原停止快照。尚无有效输出时显示「未收到任何输出，模型首字超时」，已有推理或正文后停滞显示「输出中途停滞，模型流式空闲超时」。即使只有心跳、纯角色或空增量持续到达也不会延后截止点。

### 回归用例和原始输出

先只增加测试，用未修改的实现运行下列命令。再修复，保留原断言。新增 6 项，其中正式聊天页面的 1 项仅在完整版运行。另加强 2 项既有页面提示断言。使用模拟 HTTP 和虚拟时钟，未调用真实服务。日志均在 `build/m2a`。

```powershell
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --concurrency=1 test/ai_lesson_test.dart --plain-name "M2A S1"
```

修复前 `rework1-red.log` 的失败行和结果如下。旧版在 150 秒就误停，因此持续推理的总时限用例未到 180 秒。只有心跳和空帧的正向约束当时已通过。

```text
Expected: null
  Actual: AiEndpointException:<模型首字超时（150 秒），已停止后续请求>
00:00 +0 -1: M2A S1 推理进度 连续推理 160 秒后交付正文 [E]
Expected: null
  Actual: AiEndpointException:<模型流式空闲超时（45 秒），已停止后续请求>
00:00 +0 -2: M2A S1 推理进度 两段正文之间仅有 60 秒推理 [E]
Expected: null
  Actual: AiEndpointException:<模型流式空闲超时（45 秒），已停止后续请求>
00:00 +0 -3: M2A S1 推理进度 两段正文之间仅有 60 秒摘要 [E]
Expected: contains '任务超时（180 秒）'
  Actual: '模型首字超时（150 秒），已停止后续请求'
00:00 +1 -4: M2A S1 推理进度 连续推理受 180 秒任务和费用上限约束，迟到回包不写入 [E]
Expected: exactly one matching candidate
  Actual: _TextContainingWidgetFinder:<Found 0 widgets with text containing 流式空闲超时: []>
00:01 +8 -5: M2A S1 推理进度 仅收到推理后停滞，正式页面显示流式空闲超时 [E]
Expected: exactly one matching candidate
  Actual: _TextContainingWidgetFinder:<Found 0 widgets with text containing 未收到任何输出: []>
00:02 +8 -6: M2A S1 正式停止快照保留首字前卡死原因，迟到回复不能进入下一轮 [E]
Expected: exactly one matching candidate
  Actual: _TextContainingWidgetFinder:<Found 0 widgets with text containing 输出中途停滞: []>
00:02 +8 -7: M2A S1 正式停止快照保留中途断流原因，迟到回复不能进入下一轮 [E]
00:02 +8 -7: Some tests failed.
```

修复后的独立对照 `rework1-control.log` 保留测试名和结果行。

```text
00:00 +0: M2A S1 推理进度 连续推理 160 秒后交付正文
00:00 +1: M2A S1 推理进度 两段正文之间仅有 60 秒推理
00:00 +2: M2A S1 推理进度 两段正文之间仅有 60 秒摘要
00:00 +3: M2A S1 推理进度 只有心跳、空增量和角色帧仍在 150 秒首字超时
00:00 +4: M2A S1 推理进度 连续推理受 180 秒任务和费用上限约束，迟到回包不写入
00:00 +5: M2A S1 首字 125 秒，持续输出跨过 150 秒仍完整交付
00:00 +6: M2A S1 等响应头 125 秒后仅剩 25 秒首字预算
00:00 +7: M2A S1 S3 重试不重启整轮截止时间
00:00 +8: M2A S1 连接 超时取消，心跳与迟到片不续命、不写入
00:00 +9: M2A S1 首字 超时取消，心跳与迟到片不续命、不写入
00:00 +10: M2A S1 流式空闲 超时取消，心跳与迟到片不续命、不写入
00:00 +11: M2A S1 任务 超时取消，心跳与迟到片不续命、不写入
00:00 +12: M2A S1 推理进度 仅收到推理后停滞，正式页面显示流式空闲超时
00:02 +13: M2A S1 正式停止快照保留首字前卡死原因，迟到回复不能进入下一轮
00:03 +14: M2A S1 正式停止快照保留中途断流原因，迟到回复不能进入下一轮
00:03 +15: All tests passed!
```

### 独立副本检测力

系统临时目录中分别运行旧实现、修复对照和单处破坏三个独立副本。三份使用同一份最终测试，旧实现仅还原 `a361c24` 的两个生产文件。破坏副本只把 `_progressLength` 改成 `text.length + _toolLength`，保留推理解析、超时文案与所有预算。在 `rework1-mutated.log` 中有 5 项再次失败。

```text
  Actual: AiEndpointException:<未收到任何输出，模型首字超时（150 秒），已停止后续请求>
00:00 +0 -1: M2A S1 推理进度 连续推理 160 秒后交付正文 [E]
  Actual: AiEndpointException:<输出中途停滞，模型流式空闲超时（45 秒），已停止后续请求>
00:00 +0 -2: M2A S1 推理进度 两段正文之间仅有 60 秒推理 [E]
  Actual: AiEndpointException:<输出中途停滞，模型流式空闲超时（45 秒），已停止后续请求>
00:00 +0 -3: M2A S1 推理进度 两段正文之间仅有 60 秒摘要 [E]
  Actual: '未收到任何输出，模型首字超时（150 秒），已停止后续请求'
00:00 +1 -4: M2A S1 推理进度 连续推理受 180 秒任务和费用上限约束，迟到回包不写入 [E]
  Actual: _TextContainingWidgetFinder:<Found 0 widgets with text containing 流式空闲超时: []>
00:02 +8 -5: M2A S1 推理进度 仅收到推理后停滞，正式页面显示流式空闲超时 [E]
00:03 +10 -5: Some tests failed.
```

`rework1-checksums.log` 沿用第 3 节的 SHA-256 口径。故障只写入临时副本，恢复后复核并移除临时目录。

```text
workspace before 311 62401f90d90f0345c395bdb8a7ff01b7c098970ce93ad9ecba5d274aebee1c04
test SHA-256 38fdc427638ec53d03d2aa7cab1c9bfe95720aebfc066095b2dbaa16f0e55c3d
old exit=1 00:03 +8 -7: Some tests failed.
control 311 62401f90d90f0345c395bdb8a7ff01b7c098970ce93ad9ecba5d274aebee1c04
control exit=0 00:03 +15: All tests passed!
mutated 311 c3ceede66d13bd11b2c83f0bfe15158b5958b67316696f2361cf380f604aa326
mutated exit=1 00:03 +10 -5: Some tests failed.
restored 311 62401f90d90f0345c395bdb8a7ff01b7c098970ce93ad9ecba5d274aebee1c04
workspace after 311 62401f90d90f0345c395bdb8a7ff01b7c098970ce93ad9ecba5d274aebee1c04
temporary root removed True
```

### 工程复测

使用 `build/m2a/sdk` 下的本机同版 Flutter 副本。以下为 `rework1-analyze.log`、`rework1-store.log` 和 `rework1-full.log` 的原始结果行，退出码均为 0。

```text
flutter analyze --no-pub
No issues found! (ran in 57.9s)

flutter test --no-pub --reporter expanded
00:55 +902 ~2: All tests passed!

flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
01:17 +1002: All tests passed!
```

商店版由 897 通过增至 902 通过，跳过仍为 2 项。完整版由 996 通过增至 1002 通过，无跳过。无删除或减少项。
