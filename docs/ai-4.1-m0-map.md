# M0 依赖与回归对照

基于 `0482b7e` 的调用点清点。文件相对 `lib/features/ai/`，下表中的 UI 目录指 `generative_ui/`。实施范围见 [工作单](archive/ai-4.1-m0-workorder.md)，正式契约见 [架构](ai-architecture.md)。这里只记录变更去向。

|文件及函数|处置|依据|
|---|---|---|
|../workspaces/workspace.dart · Workbook.read/toJson、UiLanguage|只读回放|旧配置、消息需要往返，不能决定下一次请求。|
|../../settings_tab.dart · 开发者组，../../ai_settings.dart · uiMode，UI/lesson_view.dart · showLessonPreview|删除|去掉入口、档位与示例切换，保留组件语言本机预览。|
|assistant.dart · request/_runRequest/streaming，chat_turn.dart · StoppedTurn|迁入统一链路|保留发送前授权、编辑来源、渲染探测、停止与重发，限用同一协议。|
|turn_input.dart · directSearch/prepare/recordQuestion|迁入统一链路|只允许显式单次公开搜索进入确认，保留附件、卡片、私有值、禁用工具、剧情和凭据限制。|
|turn_decision.dart · resolve/declinesTools/_restrictedQueries/_declined/allowsQuery、ConversationScene.resolve，skills.dart · readScopes|迁入统一链路|只确定用户限制、可读范围、场景和话题边界，仍须核对能力授权。|
|turn_decision.dart · teaching/explanationOnly/v2、ReplyDepth 讲解分档|删除|不通过教学标签选择生成、工具或修订。|
|turn_shape.dart · refersBack/startsTopic/subject/title/independentSubject/concise，lesson_topic.dart · previous/withQuestion，session.dart · lessonStart，history_window.dart · select|迁入统一链路|只供历史截取、相邻主题和控件承接使用，不能决定是否画图。|
|UI/prompt.dart · declined/requestsSvgSource/requestsTextDrawing/keepSvgCode|迁入统一链路|保留对文字、代码和拒图要求的识别，用于提示和实际展示。|
|UI/prompt.dart · stripGugaUiDecisionMarker、gugaUiBasicTypes，UI/inline_steps.dart · expandInlineFigure|只读回放|标志清理移至 `UI/decision_marker.dart`，基础类型并入 `UI/inline_steps.dart`。解码旧简写与组件属性，不向模型介绍旧协议。|
|UI/prompt.dart · GugaUiPromptBuilder.build/rules/basicRules/compositionRules/lessonGuidance/asksForExplanation/interactive/requiresStepper/shouldSupplement 等、GugaUiMode|删除|整组旧提示、按题型判定和补图专用条件没有其他正式消费者。|
|chat_dispatch.dart · execute/fail，turn_answer.dart · _complete/finish/_record，agent.dart · runAgent/model/validate，tools.dart · agentPrompt|迁入统一链路|指令、预算、工具注册、拒绝和交付共用一条路径，授权后附宿主业务协议。|
|turn_answer.dart · replyProtocols 旧选择、_remember，agent.dart · 旧提示与紧凑分支|删除|移除重复的提示构建、旧 JSON 直写和按档重试。|
|memory/memory_protocol.dart · memory_candidates 自动候选|M0 保留解析与隐藏，M3-B 接入写入|当前通过 [TurnAnswer.finish 和 MemoryService](ai-architecture.md#从原话到提交) 核验来源、去重和提交。|
|memory/memory_tools.dart · executeMemoryTool，memory/memory_service.dart · confirm，memory/memory_store.dart · undoChange，memory/periodic_review.dart · runIfDue|迁入统一链路|沿用显式工具确认、版本化撤销、周期整理与遗忘边界。|
|components/renderer.dart · gugaCardProtocolPrompt/GugaCardRenderer，components/availability_binding.dart · availabilityRequest/AvailabilityBinding.card，notice_review.dart · SessionAvailability.observe|迁入统一链路|选用 guga-card/free_time，日期只信任本轮本机查询，筛选和计划使用正式组件。|
|assistant.dart · parse/apply/revert/_nativeCard，panels.dart · _previewPlan/_cardActions，plans/plan_confirmation.dart · confirm，plans/study_plan_store.dart · 持久化|迁入统一链路|保留权限、预览、时效、会话、修订、来源去重和真实文件读回。|
|assistant.dart · _displayReply/legacyLessonCard/message，answer.dart · savedUiLanguage/code，panels.dart · _uiActionCallbacks|只读回放|旧图、SVG 和空档改由 `UI/replay.dart` 读取消息并操作本地控件，撤走可发送和保存的回调。|
|agent_reply.dart · visible/finalize/verifiedLookup，UI/lang/repair.dart · checkGugaReply|迁入统一链路|统一流式与最终协议处理，保留一次隔离修复、取消、隐私和计算歧义保护。|
|agent_reply.dart · revise/补图，reply_review.dart · assess/parameterRevision/acceptsPanel，decision_diagnostics.dart · 补图枚举|删除|仅旧引擎使用的语义审查和另一次讲解生成。|
|UI/inline_reply.dart · replayDrawings/_drawing/_validate，UI/repair.dart · deterministicUiPreRepair/validateUiRuntime/matchesFigureInput（原始数列、查找与下标），UI/figure_blocks.dart · summarizeSvgBlocks|只读回放|保留旧图解码、运行时校验、文本图恢复与安全摘要，不能发出修复请求。|
|UI/inline_reply.dart · present 中的卡片绑定|迁入统一链路|从旧图解析器拆出，只绑定已授权的业务卡。|
|UI/repair.dart · normalizeUiAnswer/repairRequest/teachingUpgradeRequest/validateRepairSemantics，UI/figure_blocks.dart · resolveMissingFigureLeads|删除|旧协议的修复、语义拒图与自动补图均无新生成消费者。|
|UI/teaching_evidence.dart · read/agreesWithDocument/_recurrence/_orderedStages/_transitions/_measurements，UI/visual_evidence.dart · read/agrees/_network/_grid，UI/curve_evidence.dart · _Curve，UI/table_trace.dart · read/_check|删除|追溯到旧版拒图和补图，不能根据题面擅自合成新图，独立数学工具不依赖这些函数。|
|calculation_tools.dart · calculationsFor，UI/lookup_anchor.dart · fromTask/followUp/same，UI/lookup.dart · 查找轨迹，UI/expression.dart · 求值，UI/figure_context.dart · figureContext，turn_history.dart · prepare/recall|迁入统一链路|保留本机核验、下标约定和有边界的历史状态，避免旧源码变成指令。|
|source_evidence.dart · SourceEvidence，notice_review.dart · 来源校验，turn_answer.dart · _checkEvidence|迁入统一链路|联网证据、引用与排期安全独立于图解的同名旧机制。|
|agent_run.dart · present/AgentRunState.apply/metrics|迁入统一链路|区分闭合图块、普通代码和宿主卡，按累计流产生独立事件。|
|tool/eval_worker_test.dart · 离线生成调用|迁入统一链路|仓库内消费者跟随生产接口，不能保留另一套生成入口。|

## 进一步清点

|函数与文件|处置|原因|
|---|---|---|
|`reply_intent.dart` · `ReplyIntent.declined/keepSvgCode`，`reply_protocol.dart` · `ReplyProtocol.present/_allowed`|迁入统一链路|流式、停止片段和最终正文共享文字偏好、业务卡类型、可读范围与查询绑定。|
|`turn_decision.dart` · `localFigures`，`chat_turn.dart` · `captureStopped`，`context_request.dart` · `ContextRequestTool` 资料来源|迁入统一链路|收窄的本机权限也约束渲染探测、已停止的图解和一次性资料申请。|
|`UI/lang/handbook.dart` · `gugaHandbookCore`，`agent.dart` · `model`|迁入统一链路|短窗口需要给历史留出空间，复用手册已有原则和语法，不引入其他生成协议。|
|`UI/replay.dart` · `savedUiLanguage/isReadOnlyReplay/isGugaFigure/replayFigure/replaySvg/replayLesson`，`assistant.dart` · `replayCards`，`panels.dart` · `_draftFromReplay`|只读回放|版本属于消息。旧卡使用内存状态，回调最多填入草稿。|
|`UI/replay_decoder.dart` · `ReplayDecoder.present/_draftOnly/replayDrawings`，`UI/replay_validation.dart` · `uiBody/validateUiRuntime`|只读回放|只解码早期 JSONL、简写和文本图，无模型请求或操作授权。|
|`UI/standard.dart` · `gugaFigurePrinciples/gugaVisualStandard/gugaBasicVisualStandard`|删除|旧系统提示已无消费者。旧样本的 `gugaTeachingIssues` 与 `gugaTeachingNeedsUpgrade` 移入 `test/fixtures/replay_standard.dart` 继续检查。|
|`test/fixtures/guga_legacy_prompts.json` · 逐字旧提示快照|删除|只供已删除的分支比对，现由 `guga_lang_prompt_test.dart` 检查真实请求、工具和预算。|
|`test/guga_lang_examples_test.dart`、`test/guga_lang_view_test.dart` · 方案样例提取|迁入统一链路|改读 `test/fixtures/guga_examples.md`，原有示例仍须解析和渲染。|
|`test/ai_structured_lesson_test.dart` · 旧图的结构、表达式、状态联动|只读回放|取自 `0482b7e` 的 23 份 JSONL 已固定在 `test/fixtures/replay_documents.json`，数值仍由独立计算核对。|
|`calculation_tools.dart` · `calculationsFor` 的 `lookup_trace`，`agent_runtime.dart` · `AgentTool.outputSchema`，`UI/lookup_anchor.dart` · `parameters/figure`|迁入统一链路|工具说明和返回值均去掉旧生成指令，只回传经校验的输入、下标和步骤。旧简写移到 `ai_agent_runtime_test.dart` 的 `_savedLookup`，保留 48 组独立算法和旧图逐项校验。|
|`test/ai_vector_test.dart` · 矢量坐标与来源、矢量简写与控件|只读回放|保留数列与本机来源拒绝、合法联动和实际节点断言。矩阵、曲线、路径的题型拒图和旧词表分档随生成器撤下。|
|`tool/eval_run.dart` · `main/_parallel`|迁入统一链路|去掉工作进程的模式选择和 `GUGA_EVAL_MODE`。旧脚本的 `v2` 占位参数仍可读，其他模式在读入任务和联网前返回 64。|
|`tool/eval_smoke_test.dart` · 两条本地输入跑通命令行、多轮、双协议、错误卡与 PNG|迁入统一链路|原双协议用例更名为「两条本地输入跑通命令行、多轮、错误卡与 PNG，拒绝旧生成入口」。保留统一协议、多轮、错误和图形断言，旧模式改验退出码、无请求与无输出。此文件不计入 `test/`。|

## 回归逐项去向

下面逐项列出相对 `0482b7e` 消失或换名的测试。路径相对 `test/`，行号取自改动前。替代列写测试名或可检索的标题片段。旧语义补图和题面证据判定已经撤下，替代项只保证仍有的行为，不宣称已能识别所有内容错误。未改名而换输入的旧图测试直接使用已保存图文或新语言。流式 SVG 安全检查保留原测试名，错误原因改读 `inspectSvg`。

|原文件与行号|原测试|删改原因|当前覆盖|
|---|---|---|---|
|`ai_agent_runtime_test.dart:275`|流式拒绝换数组的查找图，结束按原始参数本机重建，不再请求模型|新回答不再生成旧查找图。|同文件 · 流式拒绝旧查找图|
|`ai_agent_runtime_test.dart:506`|有原始数据才在本机补查找图，保留用户下标，拒绝错例、歧义和纯代码|保留原始数据与下标核验，移除补图。|同文件 · 回放查找图和计算工具|
|`ai_answer_review_test.dart:89`|丢弃偏题、失效、引入行为和不完整的修订，保留原回复，取消时不交付|移除语义修订，保留取消边界。|同文件 · 取消后即使收到完整回答、guga_lang_repair_test · 拒绝围栏之外的文字|
|`ai_availability_test.dart:61`|新旧协议只接受本轮真实范围和有限组合，纯文本、未查询及权限关闭均不出卡|旧 availability 改为回放。|同文件 · 空档协议只接受本轮真实范围、ai_chat_flows · S3|
|`ai_chat_flows.dart:296`|正式入口修订失败的调参讲解只携带独立问题，修订不再递归|不再生成旧调参图，修复只处理目标片段。|同文件 · 正式入口不能为旧协议、guga_lang_repair_test · 解析修复只替换一段|
|`ai_chat_flows.dart:609`|正式入口识别无实质内容的反问，修订不含历史、首轮原文或工具权限|反问不触发额外语义请求。|同文件 · 简短反问只发一次|
|`ai_chat_flows.dart:647`|从实际回答识别出讲解后，下一轮保留同一段教学内容|追问不再依赖回答分类。|同文件 · 回答后，下一轮保留|
|`ai_chat_flows.dart:2144`|完整规划器经统一分行预览、调整和确认，重开仓库校验真实字段和来源去重|新计划使用业务卡，旧规划器无写权限。|同文件 · S2 查询考试与空档、S3 加密旧会话|
|`ai_figure_delivery_test.dart:108`|缺图后保留可独立阅读的事实，不把未呈现的图当作依据|旧图失败后改写正文和指引的分支已撤下。|guga_lang_repair_test · 修复仍失败时保留原始源码与正文、ai_figure_delivery_test · SVG 诊断|
|`ai_figure_delivery_test.dart:145`|独立教学要求调参且交付失败时整体修订一次，禁止把新图拼到旧算例|旧版语义升级及额外请求已撤下。|guga_lang_repair_test · 解析修复只替换一段、首次求值异常与抽样异常共用一次修复|
|`ai_figure_delivery_test.dart:381`|缺失滑块的独立操作提示不可继续指向失效控件|旧图失败后改写正文和指引的分支已撤下。|guga_lang_repair_test · 修复仍失败时保留原始源码与正文、ai_figure_delivery_test · SVG 诊断|
|`ai_figure_delivery_test.dart:416`|缺图时只重放逐行复算一致的区间运算表，不从题名或不完整数字推断|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_figure_delivery_test.dart:522`|图解缺失时保留正文和就地说明，不让观察指引悬空，也不误判普通描述|旧图失败后改写正文和指引的分支已撤下。|guga_lang_repair_test · 修复仍失败时保留原始源码与正文、ai_figure_delivery_test · SVG 诊断|
|`ai_figure_delivery_test.dart:587`|静态原生卡也不能冒充联动控件、只在有可验证的过程时重建|旧版按题目或正文自动补图已撤下。|ai_structured_lesson_test · 缺范围、相互矛盾、ai_chat_flows · 正式入口不能为旧协议|
|`ai_figure_delivery_test.dart:601`|从完整有序的讲解提取可切换的原始阶段，普通列表、跳号和数据题不套用|旧版按题目或正文自动补图已撤下。|ai_structured_lesson_test · 缺范围、相互矛盾、ai_chat_flows · 正式入口不能为旧协议|
|`ai_figure_delivery_test.dart:666`|交互协议缺结束行或误用 JSON 时保留完整推演与后续解释，跳过普通代码|旧图只作回放，取消在线修复。|ai_generative_ui_test · 回放独立 JSONL 和缺失 end、guga_lang_repair_test · 解析修复只替换一段|
|`ai_figure_delivery_test.dart:688`|独立主题意外只返回图或空标题时最多请求一次定性讲解，保留图和后文|旧版语义升级及额外请求已撤下。|guga_lang_repair_test · 解析修复只替换一段、首次求值异常与抽样异常共用一次修复|
|`ai_figure_delivery_test.dart:717`|静态示意与本轮可复核的数据分工，图形属性不能充当证据|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_figure_delivery_test.dart:757`|结构图围栏的大小写、缩进、缺尾和裸标签不应泄露源码或吞掉后文|移除生成 SVG 的自动修复和诊断分支。|同文件 · SVG 诊断、明确要源码、ai_chat_flows · 正式聊天混排静态示意|
|`ai_figure_delivery_test.dart:795`|已知参数优先于任意示意图，静态图不能阻断可复算的逐步演示|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_generative_ui_test.dart:558`|GugaUiPromptBuilder 按场景动态注入，普通聊天不注入完整协议|旧版档位、教学分类或提示快照已撤下。|guga_lang_prompt_test · 五类输入共用完整前缀、预算不足才裁示例|
|`ai_generative_ui_test.dart:605`|normalizeUiAnswer 兼容无围栏严格 JSONL，支持单次安全修复与降级|旧图只作回放，取消在线修复。|ai_generative_ui_test · 回放独立 JSONL 和缺失 end、guga_lang_repair_test · 解析修复只替换一段|
|`ai_generative_ui_test.dart:759`|语义验证拦截修复结果退化为无关模板，且修复提示词不含最小示例锚定|旧版语义升级及额外请求已撤下。|guga_lang_repair_test · 解析修复只替换一段、首次求值异常与抽样异常共用一次修复|
|`ai_generative_ui_test.dart:838`|确定性补全缺失 end 记录，多 UI 围栏逐块校验且整轮最多修复一次|旧图只作回放，取消在线修复。|ai_generative_ui_test · 回放独立 JSONL 和缺失 end、guga_lang_repair_test · 解析修复只替换一段|
|`ai_generative_ui_test.dart:883`|GugaUiMode 自动/基础/完整分级与防示例锚定|旧版档位、教学分类或提示快照已撤下。|guga_lang_prompt_test · 五类输入共用完整前缀、预算不足才裁示例|
|`ai_inline_reply_test.dart:170`|同一套图形语义覆盖陌生主题、短追问、不同能力模式和紧凑上下文|按用户明确要求决定图与工具范围。|ai_no_tools_test · S4 只用文字、ai_inline_reply_test · 纯文字、源码和字符画|
|`ai_lesson_test.dart:542`|教学请求无业务工具，不带样例，首字先于 DONE，兼容被拒的思考档|改为明确拒绝工具，保留首字和兼容重试。|同文件 · 明示禁用工具不带业务协议|
|`ai_lesson_test.dart:1032`|同一会话从日程切换到独立知识题，首轮给出推演要求，追问保留该题|移除强制推演，保留切题和承接。|同文件 · 同一会话从日程切换到独立知识题|
|`ai_math_visual_test.dart:102`|主曲线与标明的辅助线可共存，单条线命中个别取样点不能掩盖错误主曲线|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_reply_decision_test.dart:38`|任意题名保留加减乘关系、变下标、实际结果、矛盾、缺项、隐私和明确拒图均降级|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_reply_decision_test.dart:61`|同一回答可恢复明确的过程示意或同单位的实测对比，不杜撰方向、单位和结果|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_reply_decision_test.dart:86`|无锚点的算法不新增请求，有效首图不重复，拒绝操作及过期补图|旧版按题目或正文自动补图已撤下。|ai_structured_lesson_test · 缺范围、相互矛盾、ai_chat_flows · 正式入口不能为旧协议|
|`ai_reply_decision_test.dart:105`|正文给出的状态可复核时，首轮结构合规但同名数值矛盾的帧不会被展示|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_reply_decision_test.dart:123`|帧和解释顺序无关，标准文档和简写同样检查同名状态与可复算的中间项|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_reply_decision_test.dart:233`|无预设教学标签的内容也可由可核对表达式驱动，简单事实正常结束|旧版按题目或正文自动补图已撤下。|ai_structured_lesson_test · 缺范围、相互矛盾、ai_chat_flows · 正式入口不能为旧协议|
|`ai_reply_decision_test.dart:242`|题面给出的下标、测量完整性和顺序优先于模型帧和正文|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_reply_decision_test.dart:254`|已知递推式、完整起点和独立终值可重建中间步骤，缺证、超界或相互矛盾则保留正文|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_reply_decision_test.dart:290`|非必要图解失败时讲解自然保留，明确要求图解时说明降级|旧图失败后改写正文和指引的分支已撤下。|guga_lang_repair_test · 修复仍失败时保留原始源码与正文、ai_figure_delivery_test · SVG 诊断|
|`ai_reply_decision_test.dart:299`|诊断区分未出图、协议错误、客户端拒绝、能力不足和通过，绝不保存自由文本|旧补图诊断枚举不再存在。|ai_agent_run_test · S6、ai_answer_review_test · 调试仅输出枚举、guga_lang_repair_test · 布局首因|
|`ai_reply_decision_test.dart:335`|依据明确的同一组状态关系就地补出逐帧推演，未知题名不注入预制示例|旧版按题目或正文自动补图已撤下。|ai_structured_lesson_test · 缺范围、相互矛盾、ai_chat_flows · 正式入口不能为旧协议|
|`ai_review_evidence_test.dart:44`|空标题和整段复读会触发一次正文补充，连词和篇幅本身不能算交付|旧版语义升级及额外请求已撤下。|guga_lang_repair_test · 解析修复只替换一段、首次求值异常与抽样异常共用一次修复|
|`ai_review_evidence_test.dart:73`|明确要求交互但模型漏掉整个面板时可修订，面板和正文要互相对应|旧版语义升级及额外请求已撤下。|guga_lang_repair_test · 解析修复只替换一段、首次求值异常与抽样异常共用一次修复|
|`ai_review_evidence_test.dart:116`|陌生两列表读取每行数值和精度，拒绝同名异值与单位冲突|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_structured_lesson_test.dart:79`|追问独立于图解。按本题补图后仍能回填，拒绝隐藏命令、重复问题和过量追问|旧建议只能回填，保留隐藏命令与重复问题检查。|同文件 · 旧追问只保留草稿、ai_chat_flows · 教学追问只回填|
|`ai_structured_lesson_test.dart:116`|结构合法的错误连接、矩阵、坐标和函数在首轮与后续正文到达时都能被识别|旧版按题面证据推断图意的拒图或重建已撤下。|ai_reply_decision_test · 保留图后给出的依据、ai_structured_lesson_test · 旧图公式、矩阵|
|`ai_structured_lesson_test.dart:186`|带排版的公式和矩阵、超出补图请求长度的本轮数据仍可就地使用|原文推断补图已撤下，保留独立数值验证。|同文件 · 旧图公式、二维数据按实际行列联动|
|`ai_teaching_components_test.dart:122`|总标准注入完整与基础两种模式的提示词|旧版档位、教学分类或提示快照已撤下。|guga_lang_prompt_test · 五类输入共用完整前缀、预算不足才裁示例|
|`ai_teaching_components_test.dart:138`|提示词描述通用组件契约，不再按题名注入内置题目|旧版档位、教学分类或提示快照已撤下。|guga_lang_prompt_test · 五类输入共用完整前缀、预算不足才裁示例|
|`ai_teaching_components_test.dart:156`|matrix 与 graph 在提示和注册表中均声明为支持能力|删除旧提示登记，保留真实组件契约。|同文件 · matrix 与 graph 在 Schema 和注册表中均声明为支持能力|
|`ai_teaching_components_test.dart:977`|升级结果更好时采用，且只请求一次|旧版语义升级及额外请求已撤下。|guga_lang_repair_test · 解析修复只替换一段、首次求值异常与抽样异常共用一次修复|
|`ai_teaching_components_test.dart:993`|升级失败或更差时保留原卡片，不降级成文字|旧版语义升级及额外请求已撤下。|guga_lang_repair_test · 解析修复只替换一段、首次求值异常与抽样异常共用一次修复|
|`ai_teaching_components_test.dart:1009`|规划器和计算器已有联动指标时不为缺图重试，明确要图或逐步时仍检查|旧版语义升级及额外请求已撤下。|guga_lang_repair_test · 解析修复只替换一段、首次求值异常与抽样异常共用一次修复|
|`ai_teaching_components_test.dart:1038`|非讲解任务与达标卡片不会额外请求模型|取消按教学分类升级。|ai_answer_review_test · 不重发简单事实、ai_chat_flows · 简短反问只发一次|
|`ai_teaching_p1.dart:155`|A5 基础提示快照和修复请求只声明兼容能力|旧版档位、教学分类或提示快照已撤下。|guga_lang_prompt_test · 五类输入共用完整前缀、预算不足才裁示例|
|`ai_teaching_p1.dart:267`|B1 过程题需要步进器，函数几何及图表探索可只用滑块|不再按题型要求特定控件。|ai_teaching_components_test · 网格路径的数值和焦点、guga_lang_repair_test · 控件没有驱动输出|
|`ai_teaching_p1.dart:311`|B3 降级、问题增多和非复制按钮不替换，升级和修复共享一次请求|旧版语义升级及额外请求已撤下。|guga_lang_repair_test · 解析修复只替换一段、首次求值异常与抽样异常共用一次修复|
|`ai_v2_history_regression_test.dart:364`|出现工具调用或切到旧版后不跨轮借用 v2 读数|旧偏好不再切换生成，工具轮仍是边界。|同文件 · 出现工具调用后不跨轮借用读数|
|`ai_visual_answer_test.dart:41`|自动补图标记逐字符隐藏，只有独立末行触发陌生主题|旧标记仅清理，不再触发补图。|同文件 · 兼容旧候选标记|
|`ai_visual_answer_test.dart:145`|自然教学、明确拒绝和非教学语境|按用户明确要求决定图与工具范围。|ai_no_tools_test · S4 只用文字、ai_inline_reply_test · 纯文字、源码和字符画|
|`ai_visual_answer_test.dart:174`|算法缺少锚点时不另造算例，概念补图只尝试一次且不能加入原文没有的标签|旧版按题目或正文自动补图已撤下。|ai_structured_lesson_test · 缺范围、相互矛盾、ai_chat_flows · 正式入口不能为旧协议|
|`guga_lang_prompt_test.dart:347`|legacy 系统提示逐字匹配改动前请求|旧版档位、教学分类或提示快照已撤下。|guga_lang_prompt_test · 五类输入共用完整前缀、预算不足才裁示例|
|`guga_lang_repair_test.dart:323`|legacy 不进入 v2 校验和修复|没有跳过统一校验的生成模式。|ai_chat_flows · S5、同文件 · 解析修复只替换一段|

## 数量复算

`5a56aac..0482b7e` 两版各新增 7 条，分别在 `ai_keyboard_test.dart` 1 条、`home_motion_test.dart` 2 条、`week_exams_test.dart` 4 条。下表将更名计作一减一增。`ai_chat_flows.dart` 由 `ai_lesson_test.dart` 仅在完整版注册，提案循环展开为 4 条，排队失效循环两版各 3 条。

|文件|移出或换名前|加入或换名后|净变动|
|---|---:|---:|---:|
|`ai_agent_run_test.dart`|0|1|+1|
|`ai_agent_runtime_test.dart`|2|2|+0|
|`ai_answer_review_test.dart`|1|1|+0|
|`ai_availability_test.dart`|1|1|+0|
|`ai_chat_flows.dart`|4|11|+7|
|`ai_figure_delivery_test.dart`|12|0|-12|
|`ai_generative_ui_test.dart`|5|1|-4|
|`ai_inline_reply_test.dart`|1|1|+0|
|`ai_lesson_test.dart`|2|2|+0|
|`ai_math_visual_test.dart`|1|0|-1|
|`ai_no_tools_test.dart`|0|2|+2|
|`ai_plan_boundary_test.dart`|0|3|+3|
|`ai_reply_decision_test.dart`|11|0|-11|
|`ai_review_evidence_test.dart`|3|0|-3|
|`ai_structured_lesson_test.dart`|3|2|-1|
|`ai_teaching_components_test.dart`|7|1|-6|
|`ai_teaching_p1.dart`|3|0|-3|
|`ai_v2_history_regression_test.dart`|1|1|+0|
|`ai_visual_answer_test.dart`|3|1|-2|
|`guga_lang_prompt_test.dart`|1|2|+1|
|`guga_lang_repair_test.dart`|1|0|-1|

商店版 `898 + 7 − 58 + 21 = 868`，另跳过 2 条。完整版 `969 + 7 − 62 + 32 = 946`。测试数量仅核对增减，判定仍看调用链和可观察行为。
