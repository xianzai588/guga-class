# 助手正式架构

本文描述当前代码。实施范围由 [4.1 计划](ai-4.1-plan.md)规定，判定依据是[公开验收规范](ai-acceptance.md)。[函数与回归对照](ai-4.1-m0-map.md)记录迁移去向。[用户说明](ai-user-guide.md)介绍实际操作。

## 一次发送

1. [AssistantPage](../lib/features/ai/assistant.dart) 的 `request` 等待配置、权限与附件准备，检查当前草稿和会话，交给 [TurnInput.prepare](../lib/features/ai/turn_input.dart)。[TurnDecision.resolve](../lib/features/ai/turn_decision.dart) 根据用户本轮原话、技能、剧情与附件确定权限。`TurnShape` 只参与历史边界和追问。`Workbook.uiLanguage` 保留存档往返，不参与请求。
2. `_runRequest` 绑定预算、当时的工作区修订、会话、服务商和取消信号。[ChatDispatch.execute](../lib/features/ai/chat_dispatch.dart) 启动 `ChatTurn`，安装 `AgentReply.configure` 与空档绑定，记录问题。[TurnHistory.prepare](../lib/features/ai/turn_history.dart) 只修改出站副本。连续追问可取同会话当前控件值，独立新话题、清空边界、工具轮和其他会话限制追溯。
3. [TurnAnswer.finish](../lib/features/ai/turn_answer.dart) 依次检查身份、按权限召回记忆、经 `_complete` 调用 [runAgent](../lib/features/ai/agent.dart)。`model` 拼接提示，[AgentRuntime](../lib/features/ai/agent_runtime.dart) 调度工具。`validate` 拦截未授权操作。流式更新交给 `AgentReply.update` 和 `AgentRun.present`。
4. `_checkEvidence` 核对联网证据，[AgentReply.finalize](../lib/features/ai/agent_reply.dart) 去除内部协议，经 [ReplyProtocol.present](../lib/features/ai/reply_protocol.dart) 处理业务块，再调用 [checkGugaReply](../lib/features/ai/generative_ui/lang/repair.dart)。`_record` 写入回答、来源及运行指标。启用且满足条件时还会进行周期记忆审查。页面接收消息、登记待确认项、解析提案并按会话策略持久化。
5. 单次检索有独立结果类型。自动模式下，`TurnInput.directSearch` 只接受明确、单一的公开检索意图。输入框的检索入口和自动直搜都经过检索词确认与提交前复核。`ChatDispatch.execute` 内的 `ChatTurn.searchOnce` 不发送聊天历史或记忆，返回来源记录。附件、卡片、角色扮演、禁用工具、禁止联网或检索词含隐私内容时不能走这条捷径。普通问答不为路由增加模型请求。

商店版保留外部回复的粘贴预览与确认。内置模型、联网、工具、记忆和图解体验由发行版能力控制。未配置接口时预览已有文字不发模型请求。

## 表达、授权与预算

- [手册](../lib/features/ai/generative_ui/lang/handbook.dart)与 `gugaAnswerStrategy` 是统一前缀。模型可选择使用 `guga` 围栏。只用文字或要求代码时，[ReplyIntent](../lib/features/ai/reply_intent.dart) 同时约束提示与输出。图解源码在受限组件运行时求值，HTML 预览另有沙箱。拒绝所有工具的轮次不发工具定义。对课表的拒绝同时限制依赖课表的统计、空档和冲突查询。本机数据组件还受当前能力权限限制。
- 本机查找工具 `lookup_trace` 返回已核验的输入、下标约定、结果和逐步轨迹。工具说明和返回值都不要求模型复制旧图解。
- 上下文不足先裁手册示例。连必要的历史空间也不足时保留原则和核心语法，用 `HistoryWindow.select` 选取历史。服务端明确报告更低上限时仅本轮缩窗。原始记录不随选窗改变。
- [AgentBudget](../lib/features/ai/agent_budget.dart) 默认限时 3 分钟，最多 9 次模型请求、3 次检索、2 次读页、24 次工具尝试。技能默认 5 轮，复习规划 6 轮，每轮至多 6 个工具调用。重试、压缩、图解修复和周期审查共享模型预算。正常回答可一次完成。工具结果需要模型继续作答。
- `checkGugaReply` 对可识别的图块检查解析、抽样运行和页面提供的渲染诊断。满足隔离与预算条件时整轮至多请求一次图解修复。没有旧版按题型重写答案、按题目补图或额外语义评审。没有图块也可能直接交付文字。
- [AgentRun.present](../lib/features/ai/agent_run.dart) 在累计流中识别顶层闭合 `guga` 围栏，发出 `guga.figure_start`、`guga.figure`、`guga.figure_end` 和创建事件。`figures` 记录图块数，`firstFigureMs` 记录首次闭合耗时。未闭合预览、普通代码中的示例和业务卡不计入。

## 业务协议

`decision.schedule` 为真时，`runAgent.model` 将 [gugaCardProtocolPrompt](../lib/features/ai/components/renderer.dart) 传给 [agentPrompt](../lib/features/ai/tools.dart)。格式说明不授予工具和写入权限。具体查询取技能、明确限制与 `AiCapabilityPolicy` 的交集。网页、远程工具及只读任务的提案仍受生产校验约束。

|模型输出|宿主行为|
|---|---|
|`guga-card` 的 `type=study_plan`，`data.items` 给出日期、起止、科目与任务|`GugaCardRenderer` 出卡，`_previewPlan` 打开 `StudyPlanPreview`，调整日期、时长、起点后重算冲突。临时会话只预览。`PlanConfirmation.confirm` 固定来源和任务身份，核对会话、工作区、修订、五分钟有效期与冲突。[StudyPlanStore.savePlan](../lib/features/ai/plans/study_plan_store.dart) 在队列中再次核对并按来源去重，保存到独立计划文件。|
|`guga-card` 的 `type=free_time`|[AvailabilityBinding.card](../lib/features/ai/components/availability_binding.dart) 只采信本轮成功的 `find_free_time` 日期范围。最短时长优先采用用户要求。组件在本机计算空档，筛选值只在内存中保留。空档技能查询成功且允许展示时可由宿主补上筛选卡。|
|`json` 围栏的 `courses`、`exams`|`changePayload` 提取提案，`parseAiReply` 解析操作，页面 `parse` 生成勾选预览。`apply` 核对当前待确认项与修订后通过 `WorkspaceStore.change` 应用，`revert` 依赖应用后的修订。切换会话清除待确认项。|

**空档采用工作单选项 (a)**。它已经有专用类型、查询绑定和 Flutter 组件，沿用 `guga-card` 可以复用同一处权限检查与日期校验。新回答不解释或执行 `guga-ui` 指令，不为旧 `kind=availability` 开生成白名单。

## 历史回放和记忆

[回放模块](../lib/features/ai/generative_ui/replay.dart) 解释消息自己的版本。旧 JSONL 与简写使用受限解析器、状态注册表和本机组件，安全 SVG 由 `parseSafeSvg` 解析。旧 `kind=availability` 映射到本机空档组件，已存 `free_time` 也能筛选。旧卡使用内存状态，不安装提交、审批或保存回调。建议按钮最多回填空草稿。重新打开消息不调用生成或修复，也不从状态文字重建批准。旧明文文件的加密迁移在页面初始化时单独进行，按需改写存储，和打开一条已加密消息是两个操作。

[executeMemoryTool](../lib/features/ai/memory/memory_tools.dart) 通过 `MemoryPolicy` 与 `MemoryService` 提议记忆操作。对话工具的写操作要求确认，`_queueConfirmation`、`_resolveMemory` 和 `MemoryService.confirm` 核对有效期与当前授权。`MemoryStore.undoChange` 校验修订。删除和清空覆盖恢复快照，遗忘标记约束周期审查。临时会话不读写长期记忆。旧 `memory_candidates` 载荷仅做兼容解析与隐藏，回答正文不直接入库。

## 对照版本

历史对照固定为 `bfb471d72322f8f00f001de9d724ceeacc69ed8d` 与 `b190041490bc09ac81dab96938cc14d1c64f49b6`。本次从 `0482b7e4c123f2966a58692b141767126614ec02` 开始。未公开评测与独立评分由监督方维护，仓库内仅存公开回归。
