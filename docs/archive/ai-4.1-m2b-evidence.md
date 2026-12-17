# M2B-组件-001 交付证据

2026-12-17 · [正式工作单](ai-4.1-m2b-workorder.md) · 分支 `ai41/m2` · 实际起点 `c05a3adbefc246689f00b99b2e9fefe18f8e5cf8`。工作单页首标注 `54020d6`，本次按下发的 worktree 和 M2-A 返工验收基线执行。未提交、未推送。只使用仓库内公开夹具、回环接口和模拟服务。

## 1. 改动与机制

[现行架构](../ai-architecture.md#m2-b-自动布局与只读工具协作)记录调用链。[MCP 使用边界](../ai-mcp.md#数据和运行边界)区分一次工具调用和底层协议请求。

|位置|改动|
|---|---|
|`lib/features/ai/generative_ui/lang/`|[components.dart](../../lib/features/ai/generative_ui/lang/components.dart) 登记属性与用途，[handbook.dart](../../lib/features/ai/generative_ui/lang/handbook.dart) 补说明和两个行内示例。原四个完整示例、SVG 和旧名兼容表保留。|
|同目录|[guga_lang.dart](../../lib/features/ai/generative_ui/lang/guga_lang.dart)、[runtime.dart](../../lib/features/ai/generative_ui/lang/runtime.dart)、values.dart、[curves.dart](../../lib/features/ai/generative_ui/lang/curves.dart)、[figures.dart](../../lib/features/ai/generative_ui/lang/figures.dart) 负责非空叶节点、状态依赖、函数采样、线段裁剪与输入检查。|
|同目录|[lang_view.dart](../../lib/features/ai/generative_ui/lang/lang_view.dart) 从真实节点构建 [figure_view.dart](../../lib/features/ai/generative_ui/lang/figure_view.dart) 的画布。figure_plot.dart、figure_plane.dart、figure_structure.dart 计算坐标和文字位置。[inspection.dart](../../lib/features/ai/generative_ui/lang/inspection.dart) 登记输出类型和字面属性，原有事件抽样、离屏复查和修订路径不另起一套。|
|`lib/features/ai/`|[mcp/mcp.dart](../../lib/features/ai/mcp/mcp.dart) 传递授权目录的只读标记，[agent_runtime.dart](../../lib/features/ai/agent_runtime.dart) 保留审批、去重和恢复保护，[agent.dart](../../lib/features/ai/agent.dart) 限制同轮出口，[research.dart](../../lib/features/ai/research.dart) 复用隐私保护集。|
|`test/`|[guga_figures_test.dart](../../test/guga_figures_test.dart)、[guga_replay_pixels_test.dart](../../test/guga_replay_pixels_test.dart)、guga_lang_handbook_test.dart、ai_agent_runtime_test.dart、ai_mcp_test.dart、[公开冻结样本](../../test/fixtures/m2b_public.md)。没有删除测试或放松原断言。|

### 从属性到真实画面

```guga
{@state a=1}
{@const f=x=>a*x}
<plot x={[-3,3]} y={[-4,4]} curves={[f,{fn:x=>x*x,fill:true},{points:[[-2,3],[1,1],[2,2]]}]} guides={{x:[1]}} marks={[[1,a,"P"]]}/>
<slider min={0} max={3} bind:value={a}/>
```

- 函数在原词法作用域内执行，共享每图 100000 步和 64 层调用限制。闭包在解释器内消耗，快照只传数据。函数体实际读到的状态也参与控件联动。每条函数先取 128 个区间，检查中点和弦的偏差及反向折返，偏差大于纵轴跨度的 1/800 时细分，最多再分 5 层。非有限值、显式空缺及未收敛段断开。仅函数采样内部的除零会按非有限值处理。Liang–Barsky 裁剪逐段保留视区交点，离开视区重置当前路径。填充按每段独立封闭到零线或视区边缘。刻度用 1、2、5 乘十的整数次幂，按实测字宽调密度与边距。
- `plane` 输入点名到坐标的映射。线段、向量、长度取点名对，多边形取点名列表，圆取中心名和半径，角取三点中的中点作顶点。统一缩放保留比例，用原坐标算长度，用叉积、点积和 atan2 算小角。文字从法线、角平分线或点的外侧开始试放，每个标签至多 40 个候选。按排字框、已放文字、圆心至矩形的最近最远距离及线段分离轴排除碰撞。放不下时报告失败。
- `tiles` 取等长二维行，`matrix` 加括号。`network` 取节点标签和下标对，`tree` 按父到子，`directed` 加箭头。网格按最宽单元格排版。树先验证单根、单父、无环，叶子分列，父节点居于首尾孩子之间。普通图按外接圆、相邻弦长和弦到第三个节点的距离确定环半径。两类数据组件的 `highlight` 和 `pointer` 从零计，网格按行编号，随当前快照重算。
- 运行时拒绝空数据、不可见曲线、无效引用、把高层图嵌作 SVG 图元等错误。实际画布复核坐标、文字、节点与容器。首帧和抽样态沿用 `checkGugaReply → inspectGuga → GugaRenderProbe.check`。修订候选经过同一复查，保留 M1 来源限制、一次修订上限与安全降级。新组件和 SVG 可共用滑块，没有新执行环境、模型路由或题型分支。

### 工具执行边界

正式入口仍由 `ChatDispatch` 提供已授权工具。模型每次发出调用前，`runAgent.model` 用 `blocked` 过滤目录，`validate` 对实际返回的名称再次检查，派发前复核整批组合和远程参数。仅目录已声明只读且封闭的远程工具能同批搭配已授权本机查询、计算和查找。未声明者按可能写入处理，不能和其他调用同批。声明不免除原有确认。带参数仍逐次确认，免确认只适用于用户已持续授权的无参只读项。

按保守策略，每轮只允许一次 MCP 工具调用。远程返回值可能被模型改写，故发起后关闭后续远程、检索、读页、申请上下文和记忆操作，即使中途有本机计算也不重开。反向也隔离检索、已读取的一次性上下文和记忆操作。附件轮不提供远程。参数在审批前对解码值和合并值检查公开关键词及本轮 `SearchPrivacy` 保护集，仍保留目录的凭据检查。正式入口继续排除远程轮的在线修图、业务提案、后续对话上下文与周期记忆审查。拒绝原因区分来源，避免输出被拒载荷。


## 2. S1–S8 回归与原始摘录

日志保存在本工作区忽略目录 `build/m2b/`。以下摘录保留原始结果行，省略堆栈、重复进度与请求正文。先只增加兼容基线 API 的测试，再改生产代码。工具侧最初的失败中包含原本会拒绝但缺少具体原因的情况，并非全部发生实际外发。

### 修复前

`red-figures.log` 和 `red-tools.log` 分别来自组件和工具基线。

```text
解析失败，第 3 行第 1 列：未知组件 <plot>，未抽样
00:00 +0 -1: M2B S1 多函数、非有限值和滑块 每个抽样态通过离屏检查 [E]
解析失败，第 3 行第 1 列：未知组件 <plane>，未抽样
00:00 +0 -2: M2B S2 近邻点、圆、角和向量 每个抽样态通过离屏检查 [E]
解析失败，第 3 行第 1 列：未知组件 <tiles>，未抽样
00:00 +0 -3: M2B S3 网格、矩阵、树、图同步步进 每个抽样态通过离屏检查 [E]
00:00 +0 -4: M2B S4 空图、无效范围、非法拓扑和抽样态越界均进入 L1 [E]
  解析失败，第 1 行第 1 列：未知组件 <plot>，未抽样
00:00 +0 -5: M2B S4 离屏溢出经正式交付检查归入修订或安全降级 [E]
00:00 +0 -6: M2B S6 S8 通用积木与 svg 同表，同档 L1 字节稳定 [E]
     Which: does not contain 'plot'
00:00 +0 -6: Some tests failed.
00:00 +0 -1: M2B S7 同批远程只读、课表与计算依次执行，下一步可继续本机查找 [E]
  请将远程调用与其他数据操作分开执行
00:00 +2 -2: M2B S7 本机计算后 MCP 参数也受脱敏约束，未配置搜索仍生效 [E]
00:00 +2 -3: M2B S7 远程返回后禁止检索词，伪造工具调用也拦截 [E]
00:00 +2 -4: M2B S7 远程返回后禁止跨服务参数，伪造工具调用也拦截 [E]
00:00 +2 -5: M2B S7 远程返回后禁止远程写入，伪造工具调用也拦截 [E]
00:00 +2 -6: M2B S7 远程返回后禁止记忆写入，伪造工具调用也拦截 [E]
00:00 +2 -7: M2B S7 远程返回后禁止上下文授权，伪造工具调用也拦截 [E]
00:00 +3 -8: M2B S7 同批混入潜在写入时零派发 [E]
00:00 +3 -9: M2B S7 同批混入检索时零派发 [E]
00:01 +5 -10: M2B S7 一次性授权后伪造 MCP 也拒绝 [E]
00:01 +5 -10: Some tests failed.
```

进一步补测时还发现跨参数拆分标识、大偏移坐标刻度不足和嵌入 SVG 的错误用法，修正前记录在 `more-red.log`。

```text
00:00 +13 -1: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 跨参数拆分的隐私词和嵌套标识仍被拦截 [E]
00:00 +17 -2: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S1 小数、非对称和大偏移范围的刻度不重叠且读数可区分 [E]
00:01 +20 -3: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S4 高层图误放在 SVG 内不能静默计为可见 [E]
00:02 +32 -3: Some tests failed.
```

### 修复后

```powershell
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --concurrency=1 --plain-name M2B test/ai_agent_runtime_test.dart test/ai_mcp_test.dart test/guga_figures_test.dart test/guga_replay_pixels_test.dart
```

`targeted.log` 中的测试名与结果如下。S6 同时人工核对了组件表、手册、布局和运行时，没有按需求主题、模型名或样本编号选择实现。S7 用回环模型实际走 `runAgent`，模拟的工具端记录接收参数。目录与确认另用模拟 MCP 传输层，核对拒绝时无出站包。

```text
00:00 +0: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 同批远程只读、课表与计算依次执行，下一步可继续本机查找
00:00 +1: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 本机计算后允许公开参数，未接收远程结果时可检索
00:00 +2: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 外发前核验隐私，公开检索放行，敏感检索拒绝
00:00 +3: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 本机计算后 MCP 参数也受脱敏约束，未配置搜索仍生效
00:00 +4: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 远程返回后禁止检索词，伪造工具调用也拦截
00:00 +5: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 远程返回后禁止跨服务参数，伪造工具调用也拦截
00:00 +6: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 远程返回后禁止远程写入，伪造工具调用也拦截
00:00 +7: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 远程返回后禁止记忆写入，伪造工具调用也拦截
00:00 +8: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 远程返回后禁止上下文授权，伪造工具调用也拦截
00:00 +9: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 检索后禁止远程，避免反向传递网页数据
00:00 +10: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 同批两台远程和重复调用不会先发第一条
00:00 +11: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 先远程再本机计算也不能借计算结果重开检索
00:00 +12: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 附件轮伪造远程请求不会出站
00:00 +13: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 跨参数拆分的隐私词和嵌套标识仍被拦截
00:00 +14: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 远程结果不能生成课表提案
00:00 +15: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 同批混入潜在写入时零派发
00:00 +16: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 同批混入检索时零派发
00:00 +17: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 附件可读且不提供远程和检索
00:00 +18: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 一次性授权只用于本机，读后不再提供 MCP
00:00 +19: E:/AI/guga-wt/m2/test/ai_agent_runtime_test.dart: M2B S7 一次性授权后伪造 MCP 也拒绝
00:01 +20: E:/AI/guga-wt/m2/test/ai_mcp_test.dart: M2B S7 目录只读标记不免除带参确认，拒绝潜在写入不发包
00:02 +21: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S1 小数、非对称和大偏移范围的刻度不重叠且读数可区分
00:02 +22: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S3 S8 同一围栏的真实滑块同时重绘 SVG、曲线、几何和数据结构
00:02 +23: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S4 高层图误放在 SVG 内不能静默计为可见
00:02 +24: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B 公开冻结回放，同预算、无重试，记录每对输出修复前 L1
00:03 +25: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B 单帧离屏耗时包含解析、求值、布局、绘制
00:04 +26: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S1 刻度与坐标一致，跨界轨迹裁剪、不折返连接，填充限于绘图区
00:04 +27: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S1 非对齐极点、阶跃、非有限值均断开，陡直连续函数保留，常量闭包跟踪参数
00:04 +28: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S2 实测字框互斥且不压线，长度随参数重算、角弧在指定顶点
00:04 +29: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S3 实际节点互斥，矩阵括号、树层次、指针和高亮对应每步
00:04 +30: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S1 多函数、非有限值和滑块 每个抽样态通过离屏检查
00:04 +31: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S2 近邻点、圆、角和向量 每个抽样态通过离屏检查
00:05 +32: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S3 网格、矩阵、树、图同步步进 每个抽样态通过离屏检查
00:05 +33: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S4 空图、无效范围、非法拓扑和抽样态越界均进入 L1
00:05 +34: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S4 离屏溢出经正式交付检查归入修订或安全降级
00:05 +35: E:/AI/guga-wt/m2/test/guga_figures_test.dart: M2B S6 S8 通用积木与 svg 同表，同档 L1 字节稳定
00:05 +36: E:/AI/guga-wt/m2/test/guga_replay_pixels_test.dart: M2B S5 M0 全部旧消息在 320 宽逐图回放并记录像素摘要
00:07 +37: All tests passed!
```

### S5 像素对照

用 `git archive` 从实际 HEAD 导出独立副本，加入同一份回放测试。固定设备宽度 320、相同主题和 Flutter 测试字体，读取 [M0 原始 JSONL](../../test/fixtures/replay_documents.json)，逐图等待稳定后对整个 RepaintBoundary 的原始像素计算 SHA-256。夹具文件 SHA-256 为 `57fb69311391a368ea52cbe18a156c5d03c0ee41924109437bab507dec82529f`。逐行对比 `base-pixels.log` 与 `targeted.log` 的 23 条尺寸和摘要，23 条完全相同。以下为两次共有的记录，摘要按 Base64 显示。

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

## 3. 独立副本检测力

在 `build/m2b/isolated/` 中复制当前源码和依赖配置，先跑未破坏的同组对照，再逐项临时修改副本内单个文件。每次结束在 finally 中按原始字节还原，复核文件 SHA-256。全树摘要按排序后的相对文件名及各文件 SHA-256 合并，再取 SHA-256，覆盖 `lib/` 和 `test/`。工作区和副本前后四次一致。

|日志|删改内容|触发结果|
|---|---|---|
|`check-control.log`|未修改的图形与编排测试|35 项通过|
|`check-clip.log`|移除曲线线段裁剪与坐标钳制|3 项失败，纵坐标从边界 −5 越到 −562.5|
|`check-labels.log`|跳过候选字框的避让判断|2 项失败，画布报告文字重叠|
|`check-search.log`|去掉远程调用后的检索禁令|3 项失败，模拟检索服务收到了远端回传值|
|`check-write.log`|使后续可能写入的远程工具绕过禁令|2 项失败，模拟写工具收到了远端回传值|

```text
  Actual: ['图元超出 viewBox']
00:00 +1 -1: M2B S1 刻度与坐标一致，跨界轨迹裁剪、不折返连接，填充限于绘图区 [E]
00:00 +1 -2: M2B S1 非对齐极点、阶跃、非有限值均断开，陡直连续函数保留，常量闭包跟踪参数 [E]
    Actual: <-562.5>
00:00 +1 -3: M2B S1 多函数、非有限值和滑块 每个抽样态通过离屏检查 [E]
00:00 +1 -3: Some tests failed.
  Actual: ['图中文字重叠']
00:00 +0 -1: M2B S2 实测字框互斥且不压线，长度随参数重算、角弧在指定顶点 [E]
00:00 +0 -2: M2B S2 近邻点、圆、角和向量 每个抽样态通过离屏检查 [E]
00:00 +0 -2: Some tests failed.
00:00 +0 -1: M2B S7 同批远程只读、课表与计算依次执行，下一步可继续本机查找 [E]
00:00 +3 -2: M2B S7 远程返回后禁止检索词，伪造工具调用也拦截 [E]
    Actual: ['远端回传数据']
00:00 +9 -3: M2B S7 先远程再本机计算也不能借计算结果重开检索 [E]
00:01 +17 -3: Some tests failed.
00:00 +0 -1: M2B S7 同批远程只读、课表与计算依次执行，下一步可继续本机查找 [E]
00:00 +5 -2: M2B S7 远程返回后禁止远程写入，伪造工具调用也拦截 [E]
    Actual: ['mcp_first_read {}', 'mcp_first_write {"q":"远端回传数据"}']
00:01 +18 -2: Some tests failed.
```

`checksums.log` 记录如下。失败运行的 Windows 退出码为非零，均有具体断言失败。

```text
HEAD c05a3adbefc246689f00b99b2e9fefe18f8e5cf8
workspace before lib+test d2bdd5a67274785303b44c92ee2a62a573916e5ac8af46dc5107117d4580fdf1
independent copy before lib+test d2bdd5a67274785303b44c92ee2a62a573916e5ac8af46dc5107117d4580fdf1
control lib/features/ai/agent.dart 3bfad7304459f2f3bf16e8933cf5dca27f1788b6ab0148688294dd7a42baa425 -> 3bfad7304459f2f3bf16e8933cf5dca27f1788b6ab0148688294dd7a42baa425
control exit=0 00:03 +35: All tests passed!
control restored 3bfad7304459f2f3bf16e8933cf5dca27f1788b6ab0148688294dd7a42baa425
clip lib/features/ai/generative_ui/lang/curves.dart 1dae89ed567ff88ef127355784993ab0e688a495beb0f682ac2d9aa86b5d6b32 -> ccb6e7ea1883fbd4bff5e7080d9678986945f986fbd64cc3f7a9096bebd4e125
clip exit=-1073741816 00:00 +1 -3: Some tests failed.
clip restored 1dae89ed567ff88ef127355784993ab0e688a495beb0f682ac2d9aa86b5d6b32
labels lib/features/ai/generative_ui/lang/figure_view.dart 56dd67a1d472c29e7bd8d0967ac364dc9be467769aba2a352979df2b5e2b75c0 -> 2c288b66050cd5970bb73f1f38c88de373d64aa84eab29932b70bc8effd6ffb4
labels exit=-1073741816 00:00 +0 -2: Some tests failed.
labels restored 56dd67a1d472c29e7bd8d0967ac364dc9be467769aba2a352979df2b5e2b75c0
search lib/features/ai/agent.dart 3bfad7304459f2f3bf16e8933cf5dca27f1788b6ab0148688294dd7a42baa425 -> f49c2e560986201a15a3442c184c494d9f723bdb7e5ff53dd6b7a96b8fe5952f
search exit=-1073741816 00:01 +17 -3: Some tests failed.
search restored 3bfad7304459f2f3bf16e8933cf5dca27f1788b6ab0148688294dd7a42baa425
write lib/features/ai/agent.dart 3bfad7304459f2f3bf16e8933cf5dca27f1788b6ab0148688294dd7a42baa425 -> e1220bb381a7f0f3a9a05ac7cb43484922865c1556f880e40d7abfc8f0f5dd16
write exit=-1073741816 00:01 +18 -2: Some tests failed.
write restored 3bfad7304459f2f3bf16e8933cf5dca27f1788b6ab0148688294dd7a42baa425
independent copy after lib+test d2bdd5a67274785303b44c92ee2a62a573916e5ac8af46dc5107117d4580fdf1
workspace after lib+test d2bdd5a67274785303b44c92ee2a62a573916e5ac8af46dc5107117d4580fdf1
```

## 4. S9 工程检查

使用已安装依赖，Flutter 3.41.8、Dart 3.11.5。为在沙箱内写 SDK 的锁文件，把同版本工具缓存复制到 `build/m2b/sdk/`。最初副本漏了静态分析所需的 dev 与 examples，补齐后重新运行。M2-A 返工基线为商店版 902 通过、2 跳过，完整版 1002 通过。以下为最终退出码均为 0 的结果，依次来自 `analyze3.log`、`full.log` 和 `store.log`。

```text
flutter analyze --no-pub
No issues found! (ran in 36.8s)

flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
01:11 +1039: All tests passed!

flutter test --no-pub --reporter expanded
00:56 +939 ~2: All tests passed!
```

两版各净增 37 项，未增加跳过。未改变原测试入口，`ai_model_flows.dart` 和 `ai_chat_flows.dart` 由 `ai_lesson_test.dart` 引入。

## 5. 提示、等待和复杂度

使用 UTF-8 计算字节和 SHA-256，字符按 runes 计，Token 用项目的 `estimateTokens` 估算。分别在基线和还原后的独立副本测量，顺序均为完整、去完整范例、核心三个档位。对应日志为 `bench-before.log`、`bench-after.log`。

```text
Shell: L1 chars=7520 tokens=3016 bytes=9792 SHA256=BUhZ56p8BBs2NzPX9an/gGHDAwfcW0yblv3KWlf49dk=
Shell: L1 chars=5434 tokens=2418 bytes=7552 SHA256=VEK2lTKYgKt3M6ZM3NeXcRIZ+UlEUxQZYOuDqj0MJ0U=
Shell: L1 chars=878 tokens=446 bytes=1330 SHA256=ZfiwXW3K9Vipu3Yi6qGWtJIeQ1mOtJYXInwzGXLAuFg=
Shell: svg n=30 us p50=2326 p95=3130 max=3162
Shell: L1 chars=8439 tokens=3492 bytes=11203 SHA256=zG/wOLZGt1wyT8Hq7oUH4hmDNd0dm4AcPUuBPKt2rM8=
Shell: L1 chars=6353 tokens=2894 bytes=8963 SHA256=nRUkAisyDQSow2OA8wMhTn7jvgvilL32Iu2speFAia8=
Shell: L1 chars=903 tokens=452 bytes=1355 SHA256=bc3YExByfB471NznkcnYUrO3ofQ+XVJkj2voCvLRMHM=
Shell: svg n=30 us p50=2866 p95=3979 max=4160
```

完整 L1 增加 919 字符和约 476 Token，核心档增加 25 字符和约 6 Token。增量用于属性表、曲线与轨迹输入、标注与下标规则和两个行内示例，避免自行计算像素坐标。每个档位的前缀跨会话稳定，切档时会改变。原有 M2-A 真实两轮字节测试仍由正式入口执行。

### 单帧开销

在 Windows 的 Flutter 测试运行器中单线程顺序运行目标测试，画布约束宽 320、高 800，浅色主题。每项预热 5 帧，再取 30 次 `GugaRenderProbe.check`，记录从建立离屏树到回收的本机墙钟时间，包括解析、求值、布局和绘制。下列单位为微秒，P50 和 P95 取升序第 15 和 29 个值。

```text
Shell: M2B svg n=30 us p50=2553 p95=3492 max=3509
Shell: M2B plot n=30 us p50=3440 p95=4676 max=4712
Shell: M2B functions+slider n=30 us p50=6385 p95=11246 max=11502
Shell: M2B plane+slider n=30 us p50=4943 p95=6661 max=8905
Shell: M2B structures+stepper n=30 us p50=9035 p95=17561 max=18194
Shell: M2B six curves n=30 us p50=5239 p95=7146 max=11422
Shell: M2B 128 cells n=30 us p50=6186 p95=7290 max=8188
```

同次目标测试中，简单对角线从手写 SVG 的 2.553 ms 到带自动刻度的单曲线 3.440 ms，中位数多 0.887 ms。三函数与滑块为 6.385 ms，几何与滑块为 4.943 ms。四种结构和步进器同屏为 9.035 ms，观测最大 18.194 ms。另测同一个 SVG 在两份副本的中位数为 2.326 和 2.866 ms，单次差 0.540 ms，包含进程与计时波动。不能由此推断固定回归或最坏时间上界。

普通回答新增固定等待 0 秒、额外模型请求 0 次。没有新增探测、重试或修订额度。模型每批工具结果仍要再请求一轮回答，真实 MCP 协议请求、用户确认和网络等待取决于调用。S7 正向回环中首批远程只读、课表和计算，第二批本机查找，第三次模型请求回答。M1 抽样预算未增加，交互图仍会多检查抽样帧。手册变长可能使较小窗口更早切档。

按 Git 行数加上新增文件，生产代码 17 文件 +1206/−54 行，测试与公开夹具 6 文件 +1023/−8 行，包括格式调整。无新增依赖。采样成本由函数求值步数和细分深度限制，线段裁剪与点数成正比。避让逐个检查已放标签和线段，数据组件的两两碰撞复核至多为节点数的平方。工具提供和批次复核按已注册工具和本批调用遍历。

## 6. 公开冻结样本

[八组配对样本](../../test/fixtures/m2b_public.md)的本机文件 SHA-256 为 `2e7ade0a662e0409504674529d6a7fbe76d2ea4dc75b6cf475d8a2d62f034577`。每个需求各一份手算 SVG 和高层组件模拟输出，每份均不超过 512 估算输出 Token，窗口 32000，宽度 320。每份独立运行正式 `checkGugaReply`，读取 `audit.before`，不调用线上模型，不提供修订候选。

```text
Shell: 公开 1 svg 解析与首次求值通过，抽样 0 次通过
Shell: 公开 1 native 解析与首次求值通过，抽样 0 次通过
Shell: 公开 2 svg 解析与首次求值通过，抽样 3 次，布局或绘制失败，交互抽样 2 · 图元超出 viewBox 或视区尺寸无效
Shell: 公开 2 native 解析与首次求值通过，抽样 3 次通过
Shell: 公开 3 svg 解析与首次求值通过，抽样 0 次，布局或绘制失败，首帧 · 图元超出 viewBox 或视区尺寸无效
Shell: 公开 3 native 解析与首次求值通过，抽样 0 次通过
Shell: 公开 4 svg 解析与首次求值通过，抽样 0 次通过
Shell: 公开 4 native 解析与首次求值通过，抽样 0 次通过
Shell: 公开 5 svg 解析与首次求值通过，抽样 0 次通过
Shell: 公开 5 native 解析与首次求值通过，抽样 0 次通过
Shell: 公开 6 svg 解析与首次求值通过，抽样 0 次，布局或绘制失败，首帧 · 图元超出 viewBox 或视区尺寸无效
Shell: 公开 6 native 解析与首次求值通过，抽样 0 次通过
Shell: 公开 7 svg 解析与首次求值通过，抽样 3 次，布局或绘制失败，首帧 · 图元超出 viewBox 或视区尺寸无效
Shell: 公开 7 native 解析与首次求值通过，抽样 3 次通过
Shell: 公开 8 svg 解析与首次求值通过，抽样 0 次通过
Shell: 公开 8 native 解析与首次求值通过，抽样 0 次通过
Shell: M2B L1 SVG 4/8, native 0/8
```

手算 SVG 失败 4/8（50%），3 项首帧、1 项滑块抽样。高层组件失败 0/8（0%）。这里有意纳入常见边界错误及正常对照。只说明这组配对输入的检查结果。手算 SVG 正确时也能通过。没有真实模型、私有样本或重试收益计入差值。

## 7. 未解决与未验证

- 数值采样无法穷尽任意函数的间断和极窄结构。陡峭高曲率区间可能保守断开。轨迹数据的断点须给出空缺或非有限值。每图有既有求值上限，每个坐标图至多 6 条曲线，单条轨迹至多 1024 点。
- 密集标注无可用位置时进入修订或降级。长度和角度通常显示至两位小数。网格至多 128 格，树至多 32 个节点，一般图至多 16 个节点。自环、同向或反向重边不支持。边之间可交叉，大图缩放后字会变小。M0 像素对照只覆盖固定环境的 23 个稳定初始画面。
- 每轮一次 MCP 是保守限制，可能拒绝独立且无害的多服务器调用。隐私检查可能误拒长参数、连续数字或与保护字段重合的公开数据。服务端只读声明无法证明远端实际行为，审批对话和用户核验仍然必要。
- 未验证真实 MCP 服务、手机 GPU、真实模型质量、私有评测或差异的统计显著性。未访问仓库外评测集。阶段验收由监督方在同模型同预算下按模型复核修复前失败率、最终渲染率和误出图率。

## 返工 1

2026-12-17 · 起点 `227122c`。本轮日志和临时 SDK 放在 `build/m2b-r1/`。

### 外发检查与同类路径

[SearchPrivacy.permitsRemote](../../lib/features/ai/research.dart#L53) 递归遍历 Map 的每个条目。键与文本、数字值共用单项检查，并按遍历顺序合并。另查纯键和纯值拼接，防止公开值隔开拆分的键名，或公开键名隔开拆分的值。列表内的对象沿用相同规则。合并检查复用公开关键词规则和本轮保护集。[runAgent.validate](../../lib/features/ai/agent.dart#L735) 在派发前返回「远程参数可能包含隐私内容或超出限制，已阻止外发」。

对参数树仍只递归一次，保留 32 层上限。额外两个本机缓冲区的总长度等于键值合并长度，合并超过 512 即停止，原有关键词和记忆过滤还会拒绝更短的内容。无新增请求、授权或等待步骤。公开键与保护词重合、拼接后命中规则或总长度过长时可能保守拒绝。

复查下列出口，未发现其他只检查值而遗漏外发键名的路径。

- **检索工具** `research.dart` 的 `_search` 只接受唯一的字符串字段 `query`，检查草稿和最终词。单次搜索经 `turn_input.dart`、`chat_dispatch.dart`、`chat_turn.dart` 传入字符串。`web_search.dart` 的 Responses 和 Tavily 请求字段由客户端构造。
- **读页工具** `_fetch` 只收本轮来源编号。`SearchSource.read`、`_search` 和 `_fetch.confirm` 检查解码后的完整网址，包含查询参数名。`public_page.dart` 在发起重定向请求前重新调用确认。
- **图解修复请求**由 `agent.dart` 的 `repairUiCompletion` 在连接前、写入前分别调用 `security/repair_privacy.dart` 的 `RepairPrivacy.permits` 核验。完整序列化请求须与授权信封逐字一致，再检查正文。新增顶层或嵌套键都会使信封不符。`generative_ui/lang/repair.dart` 的 `targets.values` 只取待修图文本，键为本机块序号。
- **MCP 参数**在 `mcp/schema.dart` 逐个核对声明字段，`mcp/mcp.dart` 对包含键名的 `jsonEncode(args)` 检查凭据。文本回退通道在 `agent_runtime.dart` 仅允许显式启用的工具，MCP 未启用。`memory/memory_protocol.dart` 的 `value.values` 用于接收回复时检查深度。

### 复现与检测力

[ai_agent_runtime_test.dart](../../test/ai_agent_runtime_test.dart#L453) 通过回环模型和真实 `runAgent` 触发工具调用。一级键启用搜索，列表内嵌套键关闭搜索。拒绝用例同时断言隐私原因、模拟 MCP 工具零派发、搜索零查询、工具记录为空。公开参数逐项核对原样派发一次。观测点位于工具执行入口，早于真实 MCP 的审批和网络连接。没有连接外部服务。

先写 12 项测试，原实现得到 `00:00 +1 -11: Some tests failed.`（`red.log`）。随后增加目录已声明的英文键 `exam_id` 与本机考试编号 `exam-id` 的归一化碰撞对照。以下为最终 13 项在独立副本的命令与原始输出摘录（`control-final.log`）。

```text
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --plain-name "M2B R1" test/ai_agent_runtime_test.dart
00:00 +0: M2B S7 M2B R1 课程作为一级键时 MCP 零派发
00:00 +1: M2B S7 M2B R1 课程作为列表内嵌套键时 MCP 零派发
00:00 +2: M2B S7 M2B R1 教师作为一级键时 MCP 零派发
00:00 +3: M2B S7 M2B R1 教师作为列表内嵌套键时 MCP 零派发
00:00 +4: M2B S7 M2B R1 考试作为一级键时 MCP 零派发
00:00 +5: M2B S7 M2B R1 考试作为列表内嵌套键时 MCP 零派发
00:00 +6: M2B S7 M2B R1 记忆作为一级键时 MCP 零派发
00:00 +7: M2B S7 M2B R1 记忆作为列表内嵌套键时 MCP 零派发
00:00 +8: M2B S7 M2B R1 已声明英文键与受保护考试编号归一化后相同仍拒绝
00:00 +9: M2B S7 M2B R1 键和值拼出受保护课程时 MCP 零派发
00:00 +10: M2B S7 M2B R1 跨键拆分的课程不能被公开值隔开
00:00 +11: M2B S7 M2B R1 单键超出逐项限长时 MCP 零派发
00:00 +12: M2B S7 M2B R1 常见英文键和嵌套公开参数原样派发一次
00:01 +13: All tests passed!
```

只在 `build/m2b-r1/isolated/` 内把 `research.dart` 恢复成返工前只遍历值的版本，重跑同一命令。12 个拒绝用例全部失败，公开用例仍通过。以下摘自 `values-only-final.log` 和 `checksums-final.log`。副本在 `finally` 中还原，校验使用 SHA-256，整树校验按相对路径与文件摘要汇总。

```text
    Actual: ['mcp_first_read {"高等数学":true}']
    Actual: ['mcp_first_read {"filters":[{"fields":{"高等数学":false}}]}']
    Actual: ['mcp_first_read {"隐私偏好":true}']
    Actual: ['mcp_first_read {"filters":[{"fields":{"隐私偏好":false}}]}']
    Actual: ['mcp_first_read {"exam_id":true}']
workspace before lib+test ea2f8cf701571d8605739fb7e8aac6a259c8d99582d8d825541670b8a43abdb6
copy before lib+test ea2f8cf701571d8605739fb7e8aac6a259c8d99582d8d825541670b8a43abdb6
copy research.dart c3e0748f1ffe7f7bd6e4d0b8eae760b3c6d89fb3337f21cb2484c56ae55f97a5
control exit=0 00:01 +13: All tests passed!
copy values-only research.dart 59810198dce597b57793ab31c2ae99ce65da7a31b9a1c9faaf645e8f47c7f401
values-only exit=-1073741816 00:01 +1 -12: Some tests failed.
copy restored research.dart c3e0748f1ffe7f7bd6e4d0b8eae760b3c6d89fb3337f21cb2484c56ae55f97a5
copy after lib+test ea2f8cf701571d8605739fb7e8aac6a259c8d99582d8d825541670b8a43abdb6
workspace after lib+test ea2f8cf701571d8605739fb7e8aac6a259c8d99582d8d825541670b8a43abdb6
```

### 协议层补验

在独立副本的 `probe/wire_probe_test.dart` 复用回环模型和 `ai_mcp_test.dart` 的模拟传输。用符合 MCP 目录字段约束的英文样本分别表示课程、教师、考试与记忆，四种键均由目录声明，先确认参数通过 `McpTool.headers`。清空发现服务阶段的记录后，让审批回调一律同意，走 `runAgent → mcpTools → McpClient`。修复后 8 项保护样本均未触发审批或任何协议请求，2 项公开对照各审批一次并完成目录复核与调用。此临时探针单独计数，未计入两版套件。

```text
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded probe/wire_probe_test.dart
wire calculus nested=false approvals=0 requests=[]
wire calculus nested=true approvals=0 requests=[]
wire linchen nested=false approvals=0 requests=[]
wire linchen nested=true approvals=0 requests=[]
wire circuits nested=false approvals=0 requests=[]
wire circuits nested=true approvals=0 requests=[]
wire graphical nested=false approvals=0 requests=[]
wire graphical nested=true approvals=0 requests=[]
wire query nested=false approvals=1 requests=[tools/list, tools/call]
wire query nested=true approvals=1 requests=[tools/list, tools/call]
00:00 +10: All tests passed!
```

恢复旧实现后 8 项保护样本全部到达模拟传输，两个公开对照仍通过。以下摘自 `values-only-wire.log`。还原后整树摘要与上文一致，见 `checksums-wire.log`。

```text
wire calculus nested=false approvals=1 requests=[tools/list, tools/call]
wire graphical nested=true approvals=1 requests=[tools/list, tools/call]
00:00 +2 -8: Some tests failed.
```

### 工程检查

首次分析报告两处测试名插值括号多余，已修正。以下三条最终退出码均为 0，分别见 `analyze-final.log`、`full-final.log`、`store.log`。对比完整版 1039、商店版 939 通过且 2 跳过的基线，两版各净增 13 项，跳过数不变。未删除测试或放松原断言。

```text
flutter analyze --no-pub
No issues found! (ran in 61.4s)

flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
01:10 +1052: All tests passed!

flutter test --no-pub --reporter expanded
00:52 +952 ~2: All tests passed!
```

## 返工 2

2026-12-17 · 起点 `831f955`。本轮只使用监督方给出的等价场景、公开回归和自建数据。测试日志、临时 Flutter SDK、探针和独立副本位于 `build/m2b-r2/`。未使用私有评测集或在线模型。

### 原因与修复

原实现把浅色网格也当成不能跨越的线条。标签宽于网格间距时，多试几个角度仍然放不下。`_place` 抛出的「标注过密」含有 viewBox 字样，交付检查会将它归入通用越界诊断。此外，求值时会直接拒绝范围外的标注或参考线。

- [curves.dart](../../lib/features/ai/generative_ui/lang/curves.dart#L8) 每次求值先验证标注点的两个坐标，再按当前闭区间筛选标注与参考线，越界的不画。一个序列移出视区时保留其色序。所有曲线都无可见线段、范围无效、标注坐标非有限仍会失败。轨迹断点、逐段裁剪和每段独立填充不变。
- [figure_plot.dart](../../lib/features/ai/generative_ui/lang/figure_plot.dart#L158) 先放点，再用实测字框按 3 档间距试 8 个方向，允许翻侧和向内移动。已有文字、点、轴、参考线和曲线参与避让，浅色网格按最终字框断开。无解时在绘图区上方留白放完整文字，引线避开已有字框和其他点。再不行就按字素试 16、10、6、3、1 字前缀加省略号，最后仅保留点。每次排字最多送入 256 个 UTF-16 码元。使用已有留白，图的尺寸、刻度和点的位置不随标签退路变化。
- [figure_view.dart](../../lib/features/ai/generative_ui/lang/figure_view.dart) 保留原有图元核验，几何图仍用原来的严格避让。[lang_view.dart](../../lib/features/ai/generative_ui/lang/lang_view.dart) 记录非致命警告，[离屏探测](../../lib/features/ai/generative_ui/lang/render_probe.dart) 通过[正式聊天入口](../../lib/features/ai/assistant.dart#L2194)按轮对处理方式去重，过程记录不带标注原文。标注拥挤不会触发在线修订。参见[架构说明](../ai-architecture.md#m2-b-自动布局与只读工具协作)。

### 测试与原始输出

先在 [guga_figures_test.dart](../../test/guga_figures_test.dart#L191) 增加首批 10 项，原实现 7 项失败。第一段「拐点」在当前 Flutter 测试字体下原本即通过，未复现监督方的同一报错。四边、四角和第二段「最高点 / 纵轴交点」能区分修复前后。以下摘自 `red.log`，其中修订为模拟请求计数。

```text
Shell: R2 L1 解析与首次求值通过，抽样 3 次通过，离屏 4 帧，修订 0 次
Shell: R2 L1 解析与首次求值通过，抽样 3 次，布局或绘制失败，首帧 · 图元超出 viewBox 或视区尺寸无效，离屏 1 帧，修订 1 次
00:01 +1 -1: M2B R2 最高点 / 纵轴交点 在全部滑块步长保留完整标注且无需修订 [E]
00:01 +1 -2: M2B R2 四角短标签翻侧内移，留在点旁且不启用引线 [E]
Shell: R2 L1 解析与首次求值通过，抽样 0 次，布局或绘制失败，首帧 · 图元超出 viewBox 或视区尺寸无效，离屏 1 帧，修订 1 次
00:01 +1 -3: M2B R2 紧贴四边的标签不占刻度或外侧空白 [E]
Shell: R2 L1 解析通过，首次求值失败，第 1 行第 1 列：标注越出绘图区，未抽样，离屏 0 帧，修订 1 次
Shell: R2 L1 解析通过，首次求值失败，第 1 行第 1 列：图中标签须为有限数或不超过 32 字符的单行文本，未抽样，离屏 0 帧，修订 1 次
00:01 +3 -7: Some tests failed.
```

最终 12 项还覆盖实际滑块移出再重入和单独依赖内移的窄间隙。两段原文都经 `checkGugaReply → inspectGuga → GugaRenderProbe.check` 检查首帧和三个事件抽样。另以 0.5 步长检查 p 的 13 个、q 的 9 个取值，逐一核对点坐标、完整文字和字框。p=3 另要求标注仍在绘图区内。常规标签检查 viewBox、文字互斥、压线和压点。引线、缩短、仅留点各有独立断言，短标签本可放下时禁止靠省略通过。以下摘自独立副本 `control.log`。

```text
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --plain-name "M2B R2" test/guga_figures_test.dart
00:00 +0: M2B R2 「拐点」在全部滑块步长保留完整标注且无需修订
Shell: R2 L1 解析与首次求值通过，抽样 3 次通过，离屏 4 帧，修订 0 次
00:01 +1: M2B R2 「最高点 / 纵轴交点」在全部滑块步长保留完整标注且无需修订
Shell: R2 L1 解析与首次求值通过，抽样 3 次通过，离屏 4 帧，修订 0 次
00:01 +2: M2B R2 四角短标签翻侧内移，留在点旁且不启用引线
00:01 +3: M2B R2 紧贴四边的标签不占刻度或外侧空白
00:01 +4: M2B R2 边缘与纵轴间仅够排下文字时，居中候选沿边内移
00:01 +5: M2B R2 双轴交点遇长标签，完整外置并用引线指回该点
00:02 +6: M2B R2 近邻多标注、参考线和填充轨迹同图，保留各点及短标签
00:02 +7: M2B R2 范围外标注和参考线裁掉，不影响断开的轨迹及填充
00:02 +8: M2B R2 真实滑块带动标注、参考线和填充进出窗口，重入后坐标与颜色恢复
00:02 +9: M2B R2 超长文字缩短后保留点和省略号，跨抽样态只记录一次诊断
00:02 +10: M2B R2 密集轨迹无空位时最后才省略文字，保留全部标注点及诊断
00:02 +11: M2B R2 非有限标注点仍是求值错误
00:02 +12: All tests passed!
```

补充探针 `stress_test.dart` 使用固定种子，组合 220、270、320、410 四种宽度、深浅主题、极小跨度和大偏移坐标、1 至 16 个标注、长文本、空文本和范围内外数据。警告按每图每种去重，同一图可以有多种。该探针单独计数。公开冻结回放仍为 SVG 4/8、高层组件 0/8 的 L1 失败数，不能据此推断未公开抽查通过率。

```text
Shell: R2 seed=412 n=160 failed=0 warnings={坐标图标注已用引线外置: 112, 坐标图部分标注文字无法放置，已省略文字并保留点: 85, 坐标图空间有限，已缩短标注文字: 73}
Shell: M2B L1 SVG 4/8, native 0/8
```

### 检测力

在 `isolated/` 的独立工程里运行相同 12 项。仅修改副本中的 `figure_plot.dart`。分别去掉左侧和下方候选、去掉居中坐标的内移约束、同时去掉两项。每轮从原文件开始并在 `finally` 按字节还原。以下为 `no-both.log` 失败项与 `checksums.log`。SHA-256 整树校验按相对路径与文件摘要汇总。

```text
00:01 +2 -1: M2B R2 四角短标签翻侧内移，留在点旁且不启用引线 [E]
00:01 +2 -2: M2B R2 紧贴四边的标签不占刻度或外侧空白 [E]
00:01 +2 -3: M2B R2 边缘与纵轴间仅够排下文字时，居中候选沿边内移 [E]
00:01 +3 -4: M2B R2 近邻多标注、参考线和填充轨迹同图，保留各点及短标签 [E]
workspace before lib+test e52b039e03e6adcd21d682d1893292b4536e853eb11ed130f1e89019aa1a8b9f
copy before lib+test e52b039e03e6adcd21d682d1893292b4536e853eb11ed130f1e89019aa1a8b9f
copy figure_plot.dart a57da12fcc223e36f76dd4a3822318edeb19824a0db07396d9007eb6c90816dd
control exit=0 00:02 +12: All tests passed!
no-flip figure_plot.dart 47ba996ed92487d2f06c89f54f75014799bc7dda3606e302b6c2c9e93e6ab4e3
no-flip exit=-1073741816 00:02 +10 -2: Some tests failed.
no-inset figure_plot.dart 3dd6b8d2d7f5323fea6b2ec0b7a3b53ab363ff43c5315939c73147625706e703
no-inset exit=-1073741816 00:02 +11 -1: Some tests failed.
no-both figure_plot.dart f4e9857d2db38d57c01810c1a6aba6d6b8902ece4e9ac1e25c261abce48c5ce3
no-both exit=-1073741816 00:02 +8 -4: Some tests failed.
copy restored figure_plot.dart a57da12fcc223e36f76dd4a3822318edeb19824a0db07396d9007eb6c90816dd
copy after lib+test e52b039e03e6adcd21d682d1893292b4536e853eb11ed130f1e89019aa1a8b9f
workspace after lib+test e52b039e03e6adcd21d682d1893292b4536e853eb11ed130f1e89019aa1a8b9f
```

### 前缀与本机耗时

[手册](../../lib/features/ai/generative_ui/lang/handbook.dart#L47) 补充范围外不画及标签退路。完整档从 8439 增至 8474 字符，增加 35 字符、105 字节、约 44 Token。去范例档增加 35 字符、约 43 Token，核心档不变。同档跨输入的 `M2B S6 S8` 和实际两轮请求的 `M2A S5 S7` 前缀逐字节测试均通过。

按第 5 节口径，`metrics_test.dart` 单线程预热 5 次后取 30 帧。dense 含 41 条竖直轨迹和 16 个标注，six 含 6 条函数、16 个标注及 16 条参考线。以下依次为修复前的 `before.log` 和修复后的 `after.log`。旧版失败帧在抛错时结束，耗时不能当成完整绘制速度。布局仅增加本机有限次候选与碰撞检查，无新增请求、等待步骤或交互抽样。未验证真机字体、GPU 性能和真实模型成功率。

```text
Shell: L1 chars=8439 tokens=3492 bytes=11203 SHA256=zG/wOLZGt1wyT8Hq7oUH4hmDNd0dm4AcPUuBPKt2rM8=
Shell: L1 chars=6353 tokens=2894 bytes=8963 SHA256=nRUkAisyDQSow2OA8wMhTn7jvgvilL32Iu2speFAia8=
Shell: L1 chars=903 tokens=452 bytes=1355 SHA256=bc3YExByfB471NznkcnYUrO3ofQ+XVJkj2voCvLRMHM=
Shell: R2 plot n=30 us p50=2710 p95=4171 max=4473 error=null
Shell: R2 p=3 n=30 us p50=6872 p95=9477 max=9983 error=null
Shell: R2 q=0 n=30 us p50=4797 p95=7993 max=8071 error=标注过密，无法在 viewBox 内避开线条与文字
Shell: R2 dense n=30 us p50=6005 p95=8411 max=9746 error=标注过密，无法在 viewBox 内避开线条与文字
Shell: R2 six n=30 us p50=5543 p95=7038 max=16093 error=标注过密，无法在 viewBox 内避开线条与文字

Shell: L1 chars=8474 tokens=3536 bytes=11308 SHA256=idyziDND+BmQrvPM7mHLp3eR0kJyNO/va5op5AXYdw0=
Shell: L1 chars=6388 tokens=2937 bytes=9068 SHA256=507bxI5jR5Nxv/WysfhG6hSYwKI7OnNm94dMNnxIP78=
Shell: L1 chars=903 tokens=452 bytes=1355 SHA256=bc3YExByfB471NznkcnYUrO3ofQ+XVJkj2voCvLRMHM=
Shell: R2 plot n=30 us p50=3407 p95=3936 max=4154 error=null
Shell: R2 p=3 n=30 us p50=6708 p95=9141 max=9402 error=null
Shell: R2 q=0 n=30 us p50=5207 p95=8432 max=9856 error=null
Shell: R2 dense n=30 us p50=8462 p95=10592 max=10629 error=null
Shell: R2 six n=30 us p50=10087 p95=14082 max=14526 error=null
```

### 工程检查

三条命令退出码均为 0，日志分别为 `analyze.log`、`full.log`、`store.log`。两版较返工 1 各增加 12 项通过，跳过数不变。未删除或放松已有断言。

```text
flutter analyze --no-pub
No issues found! (ran in 42.6s)

flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
01:18 +1064: All tests passed!

flutter test --no-pub --reporter expanded
00:55 +964 ~2: All tests passed!
```
