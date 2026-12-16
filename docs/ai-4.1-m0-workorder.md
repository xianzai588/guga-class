# AI 4.1 · M0 工作单：正式链路单轨化与文档收敛

> 本文是 [ai-4.1-plan.md](ai-4.1-plan.md) 中 M0 的任务单，只细化 M0 的边界与交付证据，不另起路线。两者冲突时以计划为准，并回报冲突。
> 编号：M0-单轨-001 · 计划基线：`5a56aac` · 代码基线：`b190041` · 日期：2026-12-16

## 1. 用户问题与本次结果

现在 App 里有两套 AI 回答链路：设置页的「图解语言」开关在 `legacy` 和 `v2` 之间切换，默认是 `v2`。两条链路能力不一致，默认的 `v2` 反而缺了业务能力：

- **复习计划、空档筛选卡在默认模式下拿不到协议。** [turn_answer.dart](../lib/features/ai/turn_answer.dart) 中的 `replyProtocols` 在 `decision.v2` 时返回空 `cards`，`agent.dart` 的 v2 提示词给 `agentPrompt` 传入的卡片协议也是空串。可是 [skills.dart](../lib/features/ai/skills.dart) 的复习技能仍要求「优先生成 study_plan 原生卡片」。也就是说，模型被要求输出一种从没被告知格式的卡片。
- **联网直搜捷径**（`TurnInput.directSearch`）只在 `legacy` 生效（[assistant.dart](../lib/features/ai/assistant.dart) 约 1920 行）。
- **记忆**：`legacy` 用 `memory_candidates` 协议，`v2` 只开放显式记忆工具（`turn_answer.dart` 约 169 行）。
- **图解统计**：`agent_run.dart` 的 `_figure` 只匹配 `guga-ui`，v2 图解不计入 `figures` / `firstFigureMs`。

**本次完成后，用户应观察到：** 不存在任何模式开关。任何新请求都只走一条正式链路。复习计划、空档筛选、课表/考试查询与变更提案在这条链路中完整可用。旧会话里的 `guga-ui` / `svg` 图解仍能正常打开、阅读和操作，但不会触发新的生成、写入或批准。

## 2. 范围

**本次做（对应计划 M0 第 1–4 项）：**

1. 删除正式生成链路中的 `legacy` 分支和模式开关。设置页去掉「图解语言」项；`Workbook.uiLanguage` 保留读取兼容，旧值不再影响生成。
2. 先做函数级依赖分析，再清理 `turn_decision.dart`、`turn_shape.dart`、`generative_ui/prompt.dart`（`GugaUiPromptBuilder`）以及 `evidence` 相关文件。下面是已知调用点，只作起点，**不是完整清单**：
   - `GugaUiPromptBuilder`：agent、agent_reply、chat_dispatch、inline_reply、repair、reply_review、tools、turn_answer、turn_decision、turn_input、assistant。
   - `TurnShape`：agent、agent_reply、history_window、lesson_topic、reply_review、turn_decision、turn_history。
   - 其中 `declined`（只要文字）、`declinesTools`、`_restrictedQueries`、`refersBack` / `startsTopic`（话题承接）属于「用户意图限制 / 上下文承接」，**默认迁入统一链路，不删**。
3. 把业务卡协议纳入统一回答协议。`decision.schedule` 为真时，模型必须拿得到 `study_plan` / `availability` / 课表考试提案的格式说明。
   - **需要明确决定的冲突**：当前空档卡走 ```` ```guga-ui ```` 围栏（`{"kind":"availability"}`，见 `components/availability_binding.dart`），而计划要求「停止生成 `guga-ui`」。
   - 二选一，并写进 `ai-architecture.md`：(a) 新生成改用 `guga-card` 等业务协议，旧 `guga-ui` availability 只读回放；(b) 把 `kind=availability` 明确登记为宿主业务协议的白名单，而不是生成式 UI。
   - 两种做法都不能让旧消息里的空档卡失效。
4. 修复 `agent_run.dart` 图解统计，让 ```` ```guga ```` 计入 `figures` / `firstFigureMs` / `guga.figure` 事件。
5. 文档收敛：
   - 新建 `docs/ai-acceptance.md`，迁移 [ai-agent-acceptance.md](ai-agent-acceptance.md) 中仍有效的条款：预览/落盘、取消与迟到回包、P0 列表、冻结与判定规则。
   - 重新声明 4.1 的范围（含 MCP、文件、记忆）和预算口径，旧的「9 次请求」等数字要么确认沿用，要么写明新口径，不能两套并存。
   - 把计划中引用旧文件的两处（计划约 212 行、235 行）改为新文件，旧文件移入 `docs/archive/`。
   - 同时写入监督约定的六条边界（见本文第 6 节）。
6. 解耦直接读取 `docs/guga-ui-language-plan.md` 的两个测试（`guga_lang_examples_test.dart`、`guga_lang_view_test.dart`），然后按计划整理 `docs/` 结构。

**本次不做：**

- M1 交付引擎、载荷级隐私检查。
- M2 模型适配和分级超时。
- M3 分层记忆，以及恢复 `memory_candidates` 自动记忆。

关于记忆，M0 只需保证统一链路**不弱于当前默认 v2** 的记忆能力（显式记忆工具、撤销、遗忘边界）；`legacy` 的自动候选能力留待 M3 按统一入口重做，在映射表中登记为「暂缺，M3 处理」。`memory_candidates` 解析器如被历史回放或 M3 需要，保留。

## 3. 前置条件

- **工作区里有用户尚未提交的改动**：课表/考试小组件、首页动效，以及 `assistant.dart` 中新增的「在课表查看」按钮。用户提交之前不要开工。开工时从包含这些提交的最新 `main` 拉分支，**不得覆盖、回退或重写**它们。
- 只用仓库内可见材料。不读取、不创建仓库外的私有评测集。
- 不推送、不改写历史。

## 4. 成功契约（可独立观察，不指定内部实现）

| # | 契约 | 怎么观察 |
| --- | --- | --- |
| S1 | 新请求只有一条正式生成链路 | 生产代码中不再有任何依据 `UiLanguage` 选择提示词、协议、交付或修复分支的路径；`legacy` 只出现在旧消息解码/回放模块中。说明：只搜不到 `legacy` 字样不算证据，要给出从 `AssistantPage` 发送到 `TurnAnswer` 完成的调用链 |
| S2 | 业务卡在统一链路可用 | 用真实生产代码、只模拟模型网络，跑通四条路径：复习计划「查询 → 预览 → 调整 → 冲突重检 → 取消（不写）→ 确认（写一次）→ 重复点确认（不重复写）→ 重新加载存储后读回」；空档筛选「查询 → 筛选卡可操作」；课表/考试变更提案「预览 → 应用 → 撤销」；旧批准在会话/工作区/课表修订变化后失效 |
| S3 | 旧消息只读回放 | `uiLanguage=legacy` 的会话中，`guga-ui`、`svg`、旧 availability 卡能渲染、能操作控件；打开、滚动、操作都不产生模型请求、存储写入或批准重放 |
| S4 | 用户限制仍然生效 | 「只用文字」「不要用工具」「别查我的课表」三类限制，在统一链路中各有正向与反向测试，例如不限制时可以查课表 |
| S5 | 配置迁移 | 已存 `uiLanguage: legacy` 的工作簿能加载，不报错，生成走统一链路；备份恢复不丢其他字段 |
| S6 | 图解统计 | 含 ```` ```guga ```` 的回答，`figures` 与 `firstFigureMs` 有值 |
| S7 | 文档唯一 | `docs/` 中没有两份互相冲突的执行或验收依据；计划、架构文档、验收文档之间的链接都有效 |
| S8 | 工程检查 | 下方三条命令全部通过 |

```powershell
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
```

## 5. 失败与保留契约

- **删除测试必须登记。** 不得为了让测试变绿而删除或放松仍有效的断言。每删一个测试，在映射表里写明原因（例如「仅测 legacy 生成模式」），以及它所覆盖的能力现在由哪个测试保证。
- **不得新增隐藏回退入口。** 包括调试开关、环境变量、按模型名或按版本回到旧链路。
- **商店版与完整版各守各的功能范围**，双版本测试都要跑。
- **等待与请求不增加。** 普通问答每轮的模型请求数不得高于基线。如果统一链路的系统提示变长（例如把卡片协议加入 v2 提示），报告增加的字符/估算 token 数，并说明是否只在 `decision.schedule` 时才注入。

## 6. 写入 `ai-acceptance.md` 的监督边界（原文要点，措辞可调整）

1. 控件检测（`drivesOutput`、有限采样）为阴性，只是诊断信号，不能单独作为删除控件的依据。
2. 隐私词表只作补充检测；能否外发还要看数据来源、接收方、用途和当前授权。
3. 「最多一次修订」属于整个用户轮次，所有实际请求都计入同一硬预算。修订不重放工具写入、批准或记忆提交。
4. 本地结构检查可以做成确定性约束；语义质量不宣称已被本地规则解决。结论限定在已执行的范围内。
5. 记忆最终提交时，重新核对主体、肯定/否定、时效、授权、版本和遗忘边界。
6. 分别记录「实现完成」「阶段验收通过」「发布通过」三种状态。

## 7. 交付证据包

1. 完整提交 SHA（可拆成多个提交，但每个提交都能编译、测试能跑）。
2. **删除/保留/迁移映射表**：逐文件到函数，列「删除 / 迁入统一链路 / 只读回放 / 暂缺待 M3」，每行一句理由。
3. S1 的调用链说明。
4. S2–S6 对应的测试名与原始输出（不要只报总数）。
5. **检测力检查**：在临时副本中依次做下面三处破坏，记录对应测试是否失败。不提交破坏代码。
   - 把卡片协议从统一提示中去掉；
   - 让确认保存执行两次；
   - 让旧消息回放触发一次模型请求。
6. 三条命令的原始输出，与第 8 节基线的对比。
7. 提示词长度变化、每轮请求数变化。
8. 未解决项与未验证项。没有真实模型或真机时，直接写「未验证」。

## 8. 对照基线（`5a56aac`，干净副本）

环境：Flutter 3.41.8 stable，Windows，执行 `flutter pub get --enforce-lockfile` 后运行，2026-12-16。

| 命令 | 结果 |
| --- | --- |
| `flutter analyze --no-pub` | No issues found |
| `flutter test --no-pub`（商店版） | 898 通过，2 跳过，0 失败 |
| `flutter test --no-pub --dart-define=GUGA_EDITION=full`（完整版） | 969 通过，0 失败 |

候选版本的通过数可以变化（删掉 legacy 专属测试、新增统一链路测试），但每一处减少都要能在映射表里找到对应条目。

## 9. 判定

- **实现完成**：S1–S8 全部满足，证据包齐全。
- **M0 阶段验收通过**：实现完成，监督复核调用链与映射表无异议，并在真实模型（用户默认配置）下手动走通以下四条，记录模型标识与结果：
  1. 复习计划确认后重启读回；
  2. 空档筛选；
  3. 一条带图讲解后拖动控件再追问；
  4. 打开一个旧会话。
  缺少真实环境时，阶段状态记为「未验证」，可以继续推进 M1 中不依赖这几条的工作。
- **退回**：任一 S 项不满足、出现未登记的测试删除，或发现隐藏回退入口。退回时会注明违反的契约和失效类型，不要求按具体样例打补丁。
