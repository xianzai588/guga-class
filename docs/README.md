# 咕嘎课程表文档索引

使用、构建和发布命令见[项目首页](../README.md)。

## 助手

|需要了解的内容|入口|
|---|---|
|配置、提问、确认、撤销和历史回放|[助手使用说明](ai-user-guide.md)|
|当前运行代码、协议、权限和存储|[正式架构](ai-architecture.md)、[附件与本地文档](ai-file-tools.md)、[远程 MCP 工具](ai-mcp.md)|
|唯一实施计划|[AI 4.1 计划](ai-4.1-plan.md)|
|下一阶段规划（草案）|[Agent Skills 与动态上下文计划](ai-next-plan.md)、[参考规范与文献](ai-next-references.md)|
|唯一验收依据|[公开验收规范](ai-acceptance.md)|
|监督方法与发布收口|[监督说明](ai-4.1-supervision.md)、[M4 工作单](ai-4.1-m4-workorder.md)、[工程证据及清理清单](ai-4.1-m4-evidence.md)|
|评测输入、逐轮记录、独立验收|[评测工具](ai-evaluation.md)、[十维验收记录模板](ai-4.1-acceptance-record.md)|
|实现追溯|[M0 函数与回归对照](ai-4.1-m0-map.md)、[M1 交付检查](ai-4.1-m1-evidence.md)、[M2-A 模型适配](ai-4.1-m2a-evidence.md)、[M2-B 组件与像素对照](ai-4.1-m2b-evidence.md)、[M3-A 图解历史](ai-4.1-m3a-evidence.md)、[M3-B 记忆](ai-architecture.md#历史回放和记忆)|

现行助手使用同一条聊天链路，图解可在本机交互，旧消息按保存版本回放。模型适配、上下文和记忆授权范围见正式架构。早期工作单已归档，按阶段查阅 [M0](archive/ai-4.1-m0-workorder.md)、[M1](archive/ai-4.1-m1-workorder.md)、[M2-A](archive/ai-4.1-m2a-workorder.md)、[M2-B](archive/ai-4.1-m2b-workorder.md)、[M3-A](archive/ai-4.1-m3a-workorder.md)、[M3-B](archive/ai-4.1-m3b-workorder.md)。

[历史归档](archive/)仅用于查阅早期设计和验证记录，包括[图解语言方案](archive/guga-ui-language-plan.md)、[自动记忆设想](archive/ai-memory-auto.md)和[旧运行时验收](archive/ai-agent-acceptance.md)。公开回归样本位于 [test/fixtures](../test/fixtures/)。

## 应用维护

- [技术说明](technical-notes.md)涵盖本机存储、学校登录、文件导入和提醒。
- [适配更新维护说明](adapter-updates.md)介绍资源打包和发布。学校适配的实现范围及待验条件见[适配更新方案](adapter-update-plan.md)和[初验记录](adapter-update-validation.md)。
- [公告维护](notice.md)介绍公告发布。

## 学校适配数据

[学校矩阵](school-matrix.md)与[校外可达性](school-reachability.md)记录 2026-12-04 的目录和网络环境。查单个入口可对照[可达性明细](school-reachability.tsv)和[脚本静态审计](adapter-audit.tsv)。网络探测、脚本启动和成功导入课表是三项独立的验证，历史结果不能保证当前可登录或可导入。
