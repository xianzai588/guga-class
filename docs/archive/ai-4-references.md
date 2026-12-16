# 咕嘎 AI 4.0 架构参考与许可证评估

> 已归档，不具实施效力。当前依据见[文档索引](../README.md)。

核对日期为 2026-12-16。本文列出正式聊天链路的技术选择及可复核的源码位置。运行时直接使用的两项框架是 LangChain.dart 和 AG-UI 社区 Dart 包。MCP 按公开协议实现客户端。其他项目用于对照设计，未在此轮加入对应 SDK、服务器或托管服务。

版本与包摘要以 [pubspec.lock](../../pubspec.lock) 为准。上游分支链接会更新，发布时应按实际打包版本复查依赖及传递依赖的许可证、版权声明和 NOTICE。以下评估范围限于列出的仓库和文件，不涵盖供应商托管服务条款，也不代表已经完成真机或发布验收。

## 执行、审批和恢复

### LangChain.dart · 直接依赖

[langchain 0.9.0](https://pub.dev/packages/langchain/versions/0.9.0) 的 [AgentExecutor](https://github.com/davidmigloz/langchain_dart/blob/main/packages/langchain/lib/src/agents/executor.dart) 将工具结果交回下一轮规划。包采用 [MIT](https://github.com/davidmigloz/langchain_dart/blob/main/packages/langchain/LICENSE)，分发时保留版权及许可声明。Dart 实现可以在 Flutter 进程内工作，无需另起服务。

[正式执行器](../../lib/features/ai/agent_runtime.dart) 将本轮可用工具放入 `ToolRegistry`，通过 `Tool.fromFunction`、`Agent.fromRunnable` 和 `AgentExecutor` 执行。宿主负责名称冲突、参数、授权、取消和实际请求预算。核对 [执行器测试](../../test/ai_agent_runtime_test.dart)。

### Anthropic · 采用文章中的分工方法

[Building effective agents](https://www.anthropic.com/research/building-effective-agents) 区分固定工作流与模型决定下一步的任务，建议按需求增加复杂度。这里引用文章观点，不引入代码或 SDK，文章本身不作为软件复制许可。

手机上每次额外推理都影响等待时间和用量。[轮次决策](../../lib/features/ai/turn_decision.dart) 和执行器允许模型直接回答或根据真实工具结果继续调用。[交付检查](https://github.com/zhouwu97/guga-class/blob/0482b7e4c123f2966a58692b141767126614ec02/lib/features/ai/reply_review.dart) 与 [答复收尾](../../lib/features/ai/agent_reply.dart) 先做本地检查，讲解与图解共享至多一次受限修订机会。审批和写入约束留在应用端。见 [修订证据测试](../../test/ai_review_evidence_test.dart)。

### OpenAI Agents SDK · 参考运行循环与观测

对照 [Python 运行器](https://github.com/openai/openai-agents-python/blob/main/src/agents/run.py)、[运行限制](https://openai.github.io/openai-agents-python/running_agents/) 和 [Tracing](https://openai.github.io/openai-agents-python/tracing/)。上游采用 [MIT](https://github.com/openai/openai-agents-python/blob/main/LICENSE)。Flutter 端已有 Dart 执行器，继续共用一套循环，避免嵌入 Python 和新增追踪数据接收方。

[AgentBudget](../../lib/features/ai/agent_budget.dart) 独立限制模型及工具请求，[AgentRun](../../lib/features/ai/agent_run.dart) 聚合轮次、工具与审批事件。使用模型接口和接入 Agents SDK 是两个独立选择。当前没有接入该 SDK 的 trace 导出器。

### LangGraph · 参考暂停点和副作用处理

[interrupt 说明](https://docs.langchain.com/oss/python/langgraph/interrupts) 与 [实现](https://github.com/langchain-ai/langgraph/blob/main/libs/langgraph/langgraph/types.py) 指出了恢复时重新执行节点的风险。上游采用 [MIT](https://github.com/langchain-ai/langgraph/blob/main/LICENSE)。移动端进程可能随时结束，直接保存可重放的写入参数和批准会带来重复操作风险。

本地 [TaskRecovery](../../lib/features/ai/task_recovery.dart) 在启用恢复时记录问题、会话与课表版本、模型标识、步骤和预算，在可能产生副作用的操作前先撤销继续入口。用户主动继续时重新检查并走授权流程。未引入图运行器、后台自动续跑或任意节点回放。核对 [恢复测试](../../test/ai_task_recovery_test.dart)。

## 聊天事件与生成式界面

### AG-UI · 直接依赖

[事件规范](https://docs.ag-ui.com/concepts/events) 和 [社区 Dart 事件类型](https://github.com/ag-ui-protocol/ag-ui/blob/main/sdks/community/dart/lib/src/events/events.dart) 提供运行、消息、工具和自定义事件。锁定 `ag_ui 0.3.0`，采用 [MIT](https://github.com/ag-ui-protocol/ag-ui/blob/main/sdks/community/dart/LICENSE)，分发时保留版权及许可声明。

[AgentRun](../../lib/features/ai/agent_run.dart) 用 Dart 事件在进程内更新聊天状态，扩展 `guga.approval_required`、`guga.source` 和 `guga.figure` 等应用事件。[进度界面](../../lib/features/ai/run_progress.dart) 消费本地状态。具体扩展需要双方约定，不能据此推定任意 AG-UI 服务器可直接替换。见 [事件测试](../../test/ai_agent_run_test.dart)。

### Vercel AI SDK · 参考分段流

对照 [Stream Protocol](https://ai-sdk.dev/docs/ai-sdk-ui/stream-protocol) 和 [消息块类型](https://github.com/vercel/ai/blob/main/packages/ai/src/ui-message-stream/ui-message-chunks.ts)，许可为 [Apache-2.0](https://github.com/vercel/ai/blob/main/LICENSE)。借鉴文本、来源、工具结果和错误分别处理的设计。Flutter 端沿用 [模型流适配](../../lib/features/ai/completion.dart) 和 AG-UI 事件，避免引入 Node.js 中转与第二套消息状态。没有声明兼容 AI SDK 的线上数据格式。

### OpenUI · 参考受限组件组合

此处指 [Thesys OpenUI](https://github.com/thesysdev/openui)，许可为 [MIT](https://github.com/thesysdev/openui/blob/main/LICENSE)。参考其 [组件库和流式渲染](https://www.openui.com/docs) 及 [OpenUI Lang 规范](https://www.openui.com/docs/openui-lang/specification)。Flutter 端保留原生绘制、触摸和局部状态，无需额外的 React 宿主或网关。

`guga-ui` 仍有自己的 [组件目录](../../lib/features/ai/generative_ui/registry.dart)、[解析器](../../lib/features/ai/generative_ui/parser.dart)、[状态](../../lib/features/ai/generative_ui/state.dart) 和 [图解修订](https://github.com/zhouwu97/guga-class/blob/0482b7e4c123f2966a58692b141767126614ec02/lib/features/ai/generative_ui/repair.dart)。原生组件按白名单解释数据，不将 OpenUI Lang 当作可执行输入。见 [图解回答测试](../../test/ai_visual_answer_test.dart)。

### Open WebUI · 参考检索工具分工

[内置工具文档](https://docs.openwebui.com/reference/built-in-tools/) 和 [工具实现](https://github.com/open-webui/open-webui/blob/main/backend/open_webui/utils/tools.py) 提供搜索、网页提取等能力。其 [Open WebUI License](https://github.com/open-webui/open-webui/blob/main/LICENSE) 第 4 条含品牌保留条件与例外。只对照交互和工具职责，不移植服务端代码、页面或品牌素材。

移动端通过 [研究工具](../../lib/features/ai/research.dart)、[网页读取](../../lib/features/ai/public_page.dart) 和 [来源证据](../../lib/features/ai/source_evidence.dart) 区分外部检索、读页、页内定位和已有来源查询。联网与外发授权由宿主检查。见 [研究访问测试](../../test/ai_research_access_test.dart)。

### RikkaHub · 参考移动端多服务配置

[Android 客户端](https://github.com/rikkahub/rikkahub) 的 [模块配置](https://github.com/rikkahub/rikkahub/blob/master/settings.gradle.kts) 可用于对照聊天、工具与界面的职责。上游采用 [AGPL-3.0](https://github.com/rikkahub/rikkahub/blob/master/LICENSE)。本次只参考交互分工，不移植 Android 模块、界面资源或源码。

咕嘎沿用 Flutter [模型配置](../../lib/ai_settings.dart) 管理接口、模型与思考强度。[远程服务目录](../../lib/features/ai/mcp/catalog.dart) 按模型接口来源隔离授权。切换同一来源下的模型仍可共享该来源的授权。

## 记忆和外部工具

### Mem0 · 参考带作用域的记忆操作

对照 [写入文档](https://docs.mem0.ai/core-concepts/memory-operations/add) 与 [记忆实现](https://github.com/mem0ai/mem0/blob/main/mem0/memory/main.py)。开源仓库采用 [Apache-2.0](https://github.com/mem0ai/mem0/blob/main/LICENSE)。移动端继续使用 [候选过滤](../../lib/features/ai/memory/memory_filter.dart)、[记忆服务](../../lib/features/ai/memory/memory_service.dart) 和 [本机存储](../../lib/features/ai/memory/memory_store.dart)，保留用户原话及授权检查，不接入 Mem0 托管服务或增加向量库。

### Hindsight · 参考写入、召回与反思分离

[Hindsight 源码](https://github.com/hindsightai/hindsight/tree/main/hindsight-api) 与 [官方说明](https://hindsight.ai/oss/faq) 区分 retain、recall 和 reflect。仓库根许可为 [MIT](https://github.com/hindsightai/hindsight/blob/main/LICENSE)。手机端没有部署其 API 服务。[本地召回](../../lib/features/ai/memory/memory_recall.dart) 与 [周期审查](../../lib/features/ai/memory/periodic_review.dart) 分开执行，后者按进度筛选候选内容，受授权策略约束。周期审查仅负责本项目的记忆整理，未实现上游完整 reflect 引擎。见 [周期审查测试](../../test/ai_memory_review_test.dart)。

### MCP · 按协议实现远程工具子集

依据 [2026-07-28 协议类型](https://github.com/modelcontextprotocol/modelcontextprotocol/blob/main/schema/2026-07-28/schema.ts)、[Streamable HTTP](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http) 与 [工具规范](https://modelcontextprotocol.io/specification/2026-07-28/server/tools)。[上游 LICENSE](https://github.com/modelcontextprotocol/modelcontextprotocol/blob/main/LICENSE) 说明正由 MIT 转向 Apache-2.0。新增代码和规范采用 Apache-2.0，未获重新授权的历史贡献仍适用 MIT，新增非规范文档采用 CC-BY-4.0。客户端独立实现，未打包上游 SDK 或复制规范文件。

移动端仅使用用户配置的远程 HTTPS 服务。[传输](../../lib/features/ai/mcp/transport.dart)、[发现和调用](../../lib/features/ai/mcp/protocol.dart) 与 [工具适配](../../lib/features/ai/mcp/mcp.dart) 分开实现。带参数或可能写入的调用需逐次批准。未提供本地进程启动、自动安装、完整 JSON Schema 或 OAuth 登录。具体限制、旧协议兼容方式及实机核验步骤见 [MCP 说明](../ai-mcp.md) 与 [回归测试](../../test/ai_mcp_test.dart)。
