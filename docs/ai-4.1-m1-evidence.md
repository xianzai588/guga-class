# M1-交付-001 交付证据

2026-12-17。对应[正式工作单](archive/ai-4.1-m1-workorder.md)。本记录仅覆盖公开回归、模拟服务和本机工程检查，阶段验收由监督方判定。

## 1. 工作区

分支 `ai41/m1`，代码基线 `67e6b22`。工作区 HEAD 为 `cc36f4b36ae72872430caad274fbc925f7118f66`，与代码基线只有工作单和文档索引差异。未提交、未推送。

|目录|文件|
|---|---|
|`lib/features/ai/`|`agent.dart`、`agent_budget.dart`、`agent_reply.dart`、`agent_run.dart`、`answer.dart`、`assistant.dart`、`chat_dispatch.dart`、`chat_turn.dart`、`completion.dart`、`turn_answer.dart`|
|`lib/features/ai/security/`|新增 `repair_privacy.dart`|
|`lib/features/ai/generative_ui/`|`svg_view.dart`|
|`lib/features/ai/generative_ui/lang/`|新增 `delivery_text.dart`，修改 `guga_lang.dart`、`inspection.dart`、`lang_svg.dart`、`lang_view.dart`、`render_probe.dart`、`repair.dart`|
|`test/`|`ai_agent_runtime_test.dart`、`ai_answer_review_test.dart`、`ai_chat_flows.dart`、`ai_lesson_test.dart`、`ai_structured_lesson_test.dart`、`guga_lang_prompt_test.dart`、`guga_lang_repair_test.dart`、`widget_test.dart`|
|`test/fixtures/`|新增 `empty-figure-projectile.md`，与公开原文的 SHA-256 均为 `059496CB88A9D8C7F3178BAD5989AEABE30EFB45F758815691A6BBD1B2ABAACA`|
|`tool/`|`eval_smoke_test.dart`、`eval_worker_test.dart`|
|`docs/`|`ai-architecture.md`、本文件 `ai-4.1-m1-evidence.md`|

## 2. 正式调用路径

[架构说明](ai-architecture.md#m1-交付检查)逐项列出来源、边界和降级方式。

- `AgentReply.finalize` → `checkGugaReply` → `_validate`。L1 解析并实际求值，验证展开后的节点、真实事件快照、布局和 SVG 边界。空循环、未展开分支、无可见子节点与只含声明的输入走同一判定。
- L2 由 `FigureReferences` 在代码之外核对图号、控件、状态和少量明确引导。缺图时本机标注，保留结论和数据。明确归属的交互缺失时不接受静态替换。未闭合围栏边界含混时不外发。流中断与输出上限由 `interruptedReply` 清理未完成图源。
- L3 的 `_revise` 只在有明确失败目标时按剩余预算合并修订，再逐项验证和采纳。`AgentBudget.model` 按轮限制一次修订，兼容重试与修订单列，共用模型次数、时间、Token 与费用预算。停止和工作区变更使回包失效。
- `TurnAnswer.finish` 收集来源与授权。`repairUiCompletion` 把即将写出的完整 JSON 在连接前、写入前交给 `RepairPrivacy.permits`。`writeSerializedRequest` 写入同一串字节。拒绝时过程面板记录隐私原因。修订不注册工具，不执行批准，不提交业务数据或记忆候选。

## 3. S1–S9 回归

以下为串行聚焦测试原始输出摘录。`+N` 是启动该项时已完成的数量，末行是最终结果。

```text
flutter test --no-pub --reporter expanded --dart-define=GUGA_EDITION=full --concurrency=1 test/guga_lang_repair_test.dart test/ai_lesson_test.dart --plain-name M1
00:00 +0: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S4 完整序列化信封逐字段拒绝越权，已授权记忆允许原接收方处理
00:00 +1: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S2 同轮修订额度在恢复后仍受请求、Token 和费用预算约束
00:00 +2: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S1 空展开独立于正文和声明语法，候选也必须有可见节点
00:00 +3: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S1 S2 明确承诺的交互不能以静态候选记成功，控件按图号核对
00:00 +4: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S2 两张独立坏图共用一份请求，修订无工具或其他副作用入口
00:00 +5: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S2 S9 修订不替换数值字面量、不引入本机数据组件
00:00 +6: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S1 S2 语法中断前的数据与交互不能被静态文字替换
00:00 +7: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S1 只标注缺失的图号、控件和状态，跳过代码和有效引用
00:00 +8: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S2 不采纳只删控件、改数据、改单位或注入业务协议的修订
00:00 +9: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S3 事实、简短、纯文字和正常图解不修订不重写
00:00 +10: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S5 边界明确的未闭合围栏可在线修复，失败无源码
00:00 +11: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S6 重置、分步、隐藏分支、间接依赖与未驱动控件完整保留
00:00 +12: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S7 离屏检查初态、滑块端点、中点和连续按钮的布局及 viewBox
00:02 +13: E:/AI/guga-wt/m1/test/ai_lesson_test.dart: M1 S1 S8 公开原文经正式入口拒绝空修订，保留数据和失败卡
00:04 +14: E:/AI/guga-wt/m1/test/ai_lesson_test.dart: M1 S2 S8 兼容重试同账，多图只修订一次，逐个验证数据和交互
00:05 +15: E:/AI/guga-wt/m1/test/ai_lesson_test.dart: M1 S3 四类正常回答逐轮只发一次，保存原文不变
00:06 +16: E:/AI/guga-wt/m1/test/ai_lesson_test.dart: M1 S4 S9 同会话已授权记忆可修，修订不能执行卡片或重复落盘
00:07 +17: E:/AI/guga-wt/m1/test/ai_lesson_test.dart: M1 S4 图内未授权个人数据不外发，过程说明隐私降级
00:07 +18: E:/AI/guga-wt/m1/test/ai_lesson_test.dart: M1 S5 流中断 区分正文截断和图解截断
00:08 +19: E:/AI/guga-wt/m1/test/ai_lesson_test.dart: M1 S5 输出上限 区分正文截断和图解截断
00:08 +20: E:/AI/guga-wt/m1/test/ai_lesson_test.dart: M1 S9 计算工具只执行一次，修订回包的工具调用不执行也不发起批准
00:09 +21: E:/AI/guga-wt/m1/test/ai_lesson_test.dart: M1 S9 停止后迟到的修订不能写入下一轮
00:09 +22: All tests passed!
```

### 修复前的失败

第一批新测试使用改动前的正式代码和原接口运行。原文在本机严格解析时首先报“第 10 行第 54 列：需要表达式，无法识别 :”。旧链路随后接受了只有声明的候选。另有独立的合法声明、条件和循环用例，直接复现首次求值成功却没有节点的缺陷。

```text
00:00 +0 -1: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S1 空展开独立于正文和声明语法，候选也必须有可见节点 [E]
  Expected: true
    Actual: <false>
  Expected: not contains '见图 2。'
  Expected: not contains '修复成功'
              '图解 1 · 修复成功'
00:00 +1 -4: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S5 边界明确的未闭合围栏可在线修复，失败无源码 [E]
  Expected: an object with length of <1>
    Actual: []
00:01 +2 -5: E:/AI/guga-wt/m1/test/guga_lang_repair_test.dart: M1 S7 离屏检查初态、滑块端点、中点和连续按钮的布局及 viewBox [E]
Expected: not contains 'Adjust the angle below'
   Which: does not contain '{@state n=3}{@const rate=7}'
Expected: an object with length of <2>
  Actual: [Instance of '_Request']
Expected: an object with length of <1>
  Actual: [Instance of '_Request', Instance of '_Request']
Expected: not contains '{@state'
            '{@state flag=\n'
   Which: does not contain '图解截断'
00:05 +3 -11: Some tests failed.
```

S3、S6 和停止后隔离迟到回包在这批测试中原本就通过，保留为防退化断言。后续先补测再修的缺口还包括只有定义的 SVG、静态候选冒充承诺的滑块、语法错误前的声明与直接写在组件里的数值、旧 CSV 续跑。

```text
  Expected: true
    Actual: <false>
  <svg height={120} viewBox="0 0 40 40"><defs/></svg>
  Expected: not contains '修复成功'
              '图解 1 · 修复成功\n'
            Expected: ... 数" value={7}/><unkno ...
              Actual: ... 数" value={8}/>\n```
  Expected: ['true', 'false', 'false']
    Actual: MappedListIterable<List<String>, String>:['true', 'true', 'true']
```

### S8 的三种证据

|输入与处理|修订请求|修复成功|安全降级|仍然失败|最终可见|
|---|---:|---:|---:|---:|---:|
|公开原文离线重放|0|0|1|0|0/1|
|回环服务，公开原文分别配合合格候选、空候选，再加一条没有正文的坏图|3|1|1|1|1/3|
|公开旧汇总三行的工作副本，仅重新汇总|历史记录为 3|2|0|1|2/3|

旧表续跑时保留所有尝试，补齐列，第三行 `repairSucceeded` 校正为 `false`。历史没有交互复验信息，无法从部分可见的多图行推断哪张修好。统计复算不代表重新调用了真实模型。

## 4. 检测力

分别在沙箱临时目录解开 `67e6b22`，复制当前 `lib` 与 `test`，核对目标和测试的散列，再各自引入一个故障。各次都成功编译，命中预期断言并以 1 退出。

|临时故障|失败用例|断言输出摘录|
|---|---|---|
|拆成每图一请求，解除整轮修订限制|S2 两张独立坏图|`Expected: an object with length of <1>`，`Which: has length of <2>`|
|将 `permits` 改为恒允许|S4 图内未授权个人数据|`Expected: an object with length of <1>`，`Actual: [Instance of '_Request', Instance of '_Request']`|
|不检查首次展开是否有可见节点|S1 空展开|`Expected: true`，`Actual: <false>`，`{@const count=9}`|
|修订后额外解析计划并调用 `savePlan` 写入测试存储|S4 S9 同会话已授权记忆可修|`Expected: empty`，`Actual: [Instance of 'StudyPlan']`|

工作区 `lib/`、`test/`、`tool/` 共 308 个文件按相对路径排序，以路径和文件 SHA-256 组成清单，再计算 SHA-256。四项检测前后均为 `6A0EA5813645F67A5FF2EEB1A0C483738BF1A1F675F93A49C67613C79E728712`。

## 5. 工程检查与原断言

使用已安装的 Flutter 3.41.8、Dart 3.11.5。沙箱不能写入原 SDK 缓存，改用 `build/` 内的同版缓存副本与已安装的 `flutter_tools.snapshot`，由该 SDK 的 `dartvm.exe` 启动，避免 Windows 沙箱子进程非零退出码异常。没有改全局 SDK 或依赖锁。

```text
flutter analyze --no-pub
No issues found! (ran in 28.3s)

flutter test --no-pub --reporter expanded
01:00 +881 ~2: All tests passed!

flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
01:09 +974: All tests passed!

flutter test --no-pub --reporter expanded tool/eval_smoke_test.dart
00:00 +0: M1 S8 公开原文和独立失败样本的汇总与实际渲染一致
02:32 +6: All tests passed!
```

商店版从 868 通过、2 跳过到 881 通过、2 跳过。完整版从 952 通过到 974 通过。没有删除测试或新增跳过。评测工具另跑。

- 旧的单目标修订断言保留在紧窗口场景。宽窗口改验目标同包、首因排序和逐项采纳。未知属性测试给邻图加上可见内容，使它仍是有效的非目标。未闭合围栏改验正文两端保留、源码隔离、失败卡与零外发。删除 `privateInput` 参数后，依赖旧签名的测试迁入实际请求审查或保留禁止额外请求的断言。
- 基线副本独立复现日期相关失败，输出 `Actual: _TextWidgetFinder:<Found 0 widgets with text "周五": []>` 和 `00:01 +0 -1: Some tests failed.`。2026-12-17 为周四，次日标题显示“明天”，星期移到日期行。`widget_test.dart` 同时断言相对标题及完整日期行，其他日期仍断言独立的“周五”。课程和跨周导航断言保留。未改今天页产品代码。

## 6. 请求、提示与耗时

- 正式入口模拟服务逐轮校验。事实、简短、仅文字和正常图解各 1 次主请求，修订均为 0，正文逐字不变。公开原文和已授权召回各 1 次主请求加 1 次修订。未授权图内个人数据只有 1 次主请求。兼容失败后重发再修两图共 3 次，其中 1 次兼容重试、1 次修订。没有为正常答案增设复核请求。
- 系统提示未改。相同公开输入 `systemChars` 为 9369 → 9369，召回用例 9494 → 9494。独立修订消息 `repairChars` 在公开原文上从 2172 变为 2208，两目标合并实测 2077，获授权的召回用例 1933。长度按 Unicode 码点计。`calls` 仅是主链诊断，实际总数看 `modelRequests` 和 HTTP 记录。
- 同一台机器上分别解出基线和候选，在 Flutter 测试环境按宽 340 运行 `AgentReply.finalize` 与真实离屏探针。每项先跑一次，再取 15 次热运行。单滑块联动 SVG 与文字，八滑块分别驱动文字。坏图用立即返回单滑块图的模拟回调。表内单位毫秒，括号内为热运行最大值，等待不含网络、服务端推理、实际接收方审查及页面持久化。

|场景|帧数变化|基线总中位（最大）|M1 总中位（最大）|总中位增加|基线离屏中位（最大）|M1 离屏中位（最大）|
|---|---:|---:|---:|---:|---:|---:|
|短文字|0 → 0|0.084（0.185）|0.111（0.225）|0.027|0|0|
|单滑块|1 → 4|10.187（16.086）|23.367（31.455）|13.180|7.546（13.405）|21.135（29.560）|
|八滑块|1 → 25|25.728（43.210）|172.860（325.577）|147.132|21.991（33.137）|165.300（317.144）|
|坏图与候选复验|1 → 4|6.544（8.818）|8.193（13.311）|1.649|5.070（7.208）|6.847（11.859）|

四项各自首次总耗时为 2.081 → 43.500、338.967 → 308.159、38.282 → 363.262、16.857 → 22.285。八滑块首次离屏为 353.594。此前一组 9 次热运行中，八滑块首次总耗时 485.879，离屏 474.441，是本机两组中观测到的最大值。测试环境的首次编译和并发负载有波动，这些值不代表设备最坏上界。检查发生在完整回复之后，未在首字前增加请求或离屏渲染。

`lib/` 的 19 个文件合计增加 1094 行、删除 239 行，含两个新增文件。没有新增依赖。每批一次后台求值任务，交互求值上限 192、交互离屏上限 24，首帧按图数另计。修订至多多一批，离屏成本随实际帧数与组件树复杂度增长。

## 7. 未解决与未验证

- 正文自然语言、换题与公式语义无法穷尽判定。只对可提取的结构和数据保留项作确定性检查。非结构化引导和解释质量的结论限定于“在冻结样本内未观察到”，仍需监督方独立复核。
- 未穷举连续操作组合、所有屏宽、字体和动画。字形、描边、标记与逐像素可见性未做完整验证。仅抽样求值失败且首帧可读时可能保留原图和诊断。无围栏且解析失败的疑似普通文本沿用原有字面展示。
- 混合来源无法可靠分离时在本机降级。隐私检查不能证明任意改写后的内容与受保护原值之间的语义关系。旧汇总无法追溯缺少的交互和授权信息。
- 真实模型重跑、真实召回会话、真实首字与修订网络延迟、真机、私有冻结集均未验证。未读取私有评测集或测试密钥。M2 模型适配与 M3 图解摘要、跨轮控件读数承接留在原阶段。
