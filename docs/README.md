# 咕嘎课程表文档索引

使用、构建和发布命令见[项目首页](../README.md)。

## 助手

|需要了解的内容|入口|
|---|---|
|配置、提问、确认、撤销和历史回放|[助手使用说明](ai-user-guide.md)|
|当前运行代码、协议、权限和存储|[正式架构](ai-architecture.md)、[附件与本地文档](ai-file-tools.md)、[远程 MCP 工具](ai-mcp.md)|
|唯一实施计划|[AI 4.1 计划](ai-4.1-plan.md)|
|唯一验收依据|[公开验收规范](ai-acceptance.md)|
|监督方法和当前任务|[监督说明](ai-4.1-supervision.md)、[M0 工作单](ai-4.1-m0-workorder.md)、[M1 工作单](ai-4.1-m1-workorder.md)、[M2-A 工作单](ai-4.1-m2a-workorder.md)、[M2-B 工作单](ai-4.1-m2b-workorder.md)、[M3-A 工作单](ai-4.1-m3a-workorder.md)、[M3-B 工作单](ai-4.1-m3b-workorder.md)、[函数与回归对照](ai-4.1-m0-map.md)|

[历史归档](archive/)仅用于查阅早期设计和验证记录，包括[图解语言方案](archive/guga-ui-language-plan.md)、[自动记忆设想](archive/ai-memory-auto.md)和[旧运行时验收](archive/ai-agent-acceptance.md)。公开回归样本位于 [test/fixtures](../test/fixtures/)。

## 应用维护

- [技术说明](technical-notes.md)涵盖本机存储、学校登录、文件导入和提醒。
- [适配更新维护说明](adapter-updates.md)介绍资源打包和发布。学校适配的实现范围及待验条件见[适配更新方案](adapter-update-plan.md)和[初验记录](adapter-update-validation.md)。
- [公告维护](notice.md)介绍公告发布。

## 学校适配数据

[学校矩阵](school-matrix.md)与[校外可达性](school-reachability.md)记录 2026-12-04 的目录和网络环境。查单个入口可对照[可达性明细](school-reachability.tsv)和[脚本静态审计](adapter-audit.tsv)。网络探测、脚本启动和成功导入课表是三项独立的验证，历史结果不能保证当前可登录或可导入。
