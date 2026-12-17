# M3A-上下文-001 交付证据

2026-12-17 · [工作单](ai-4.1-m3a-workorder.md) · [现行架构](../ai-architecture.md#图解历史) · 分支 `ai41/m3`。对照代码取下发的 HEAD `9535b1cf6207f71854c33e52c9b21c9308da00d5`，M2-B 验收基线为 `774423b`。使用仓库内公开样本、模拟 HTTP 响应与离屏绘制。未访问仓库外私有评测集。工作区未提交、未推送。

## 1. 改动和调用链

下表生产文件以 `lib/features/ai/` 为根目录。

|位置|本次行为|
|---|---|
|`generative_ui/lang/` 下的 `guga_lang.dart`、[figure_summary.dart](../../lib/features/ai/generative_ui/lang/figure_summary.dart)、`inspection.dart`、`repair.dart`，以及 `turn_answer.dart`|从 M1 首帧提取图解数据。用交付审查中实际保留的原块或采纳的修订块对应消息，记录必要的来源标记。|
|[generative_ui/figure_context.dart](../../lib/features/ai/generative_ui/figure_context.dart)、[session.dart](../../lib/features/ai/session.dart)|复用回放的版本和围栏边界，逐块替换，保留前后正文与普通代码。历史、窗口计数和压缩共享出站表示。按消息缓存，正文或语言版本改变后失效。|
|`generative_ui/lang/lang_view.dart`、`answer.dart`、[generative_ui/state.dart](../../lib/features/ai/generative_ui/state.dart)|真实交互成功绘制后登记一帧。恢复界面所需的本机标量和可发给模型的可见字段分开保存。|
|[turn_history.dart](../../lib/features/ai/turn_history.dart)、[turn_shape.dart](../../lib/features/ai/turn_shape.dart)|分别确定可承接的读数和可取回的唯一图块。保留旧 JSONL 和空档筛选已有路径。|
|`chat_dispatch.dart`、`chat_turn.dart`、[security/repair_privacy.dart](../../lib/features/ai/security/repair_privacy.dart)、[agent.dart](../../lib/features/ai/agent.dart)|传入本轮凭据和保护值，过滤历史，窗口选择后核对实际写出的 JSON。|
|[generative_ui/lang/figure_view.dart](../../lib/features/ai/generative_ui/lang/figure_view.dart)|四个组件的测量与绘制沿用 SVG 的 `theme.textTheme.bodyMedium ?? DefaultTextStyle.of(context).style`。保留图内字号、行高和用色。没有新增字体。|
|[test/ai_lesson_test.dart](../../test/ai_lesson_test.dart)、[test/ai_figure_history.dart](../../test/ai_figure_history.dart)、[test/ai_v2_history_regression_test.dart](../../test/ai_v2_history_regression_test.dart)、[test/guga_figure_font_test.dart](../../test/guga_figure_font_test.dart)|入口注册 29 项上下文测试，模拟请求可中止。两处旧源码预期迁移见第 2 节。新增 4 项截图检查。|

### 摘要与读数

同一张图在历史中占一个位置。下面两行分别是公开样本的首帧和将 A、k 调到 3、4 后的表示。

```text
〔图解初始数据，波形实验，slider 振幅(A) 1–5 初1，slider 频率系数(k) 1–6 初2，峰谷差 2，plot1，曲线2，标注点1〕
〔提问时的图解状态，仅供参考，波形实验，slider 振幅(A) 1–5 初1，slider 频率系数(k) 1–6 初2，峰谷差 6，plot1，曲线2，标注点1，当前图解控件读数〕{"图1":{"A":3,"k":4}}
```

- `GugaFigureSummary.from` 按展开后的节点顺序收集标题或首个文本、控件规格和初值、含数字的显示文字及组件数量。跳过定义、标记、透明节点和未展开分支。循环、条件、控件和数据变化由同一求值器处理。无时钟、随机数或模型调用。实际图源仍在原消息中。
- 每块最多 300 个 UTF-16 码元，最多 12 组控件信息、8 条读数。给当前数值字典优先留位，字典上限 164 个码元，末尾 JSON 保持可独立解码。标签可截短，整项放不下时跳过。复选、选择等状态用可见值或标签表达。无法安全提取的图用 `〔图解〕` 占位。
- 新回复复用首次检查。旧存档缺少检查结果时只补一次本地 `inspectGuga(limit: 0)`，随后复用缓存。注册表只在本机留最近 32 个交互帧，每帧最多 32 个用于恢复的事件目标标量，字符串上限 256 个码元。摘要和临时状态均不落盘。
- 工作区、会话、回复 ID 或旧消息位置、图块下标、源码须匹配。最近一条合格带图回复内以注册顺序选最后成功交互的图，调回初值也算。新图未操作时用该图初值，阻止借用更早图的状态。无图普通问答可跨过。明确换题、清空、场景切换、私密轮次和工具边界限制回溯。含糊问法允许带读数。`_priorTurn` 保持原样，V2 读数无需命中它。

### 源码、隐私与窗口

1. 只有明确修改、沿用或在图上继续构建才尝试定位。按可回溯话题中的时间顺序计算图号，也识别唯一完整标题、Markdown `>` 引用单图回复的一整行正文。邻近单图可用明确指代。引用中的命令本身没有编辑权限。否定、多义、冲突或无匹配时不给源码。成功时仅用指定原块代替该块摘要，关闭本次临时读数，其他图保留初始摘要。
2. `ChatSession.inHistory` 在原始记录上核对问答来源。有 V2 图的附件、业务卡、剧情、状态记录、失败、联网、远程、已召回记忆或未获准的工具轮从历史成对排除。新记录用 `privateFigures` 和 `publicFigureTools` 保留来源结论。旧工具记录缺少明确许可时保守处理。既有普通对话和旧版回放仍按原规则处理。
3. 图源和求值后文字共用 M1 敏感字段检查。对待发摘要及取回原文再查本轮凭据和 `SearchPrivacy` 保护值，没有联网服务时也保护附件片段。M2-A 的 `HistoryWindow.select` 依实际大小选整条历史，窄窗可丢弃原图。`FigureHistoryPrivacy` 冻结批准的角色和内容，`runAgent` 在发送前对照实际序列化载荷的历史区，只允许按原顺序删减。篡改即中止写出。L1 手册不变，读数提示沿用已有动态层。M1 独立修图请求仍仅含一个用户消息。

## 2. S1–S8 与 S10 原始输出

### 复现过程和断言登记

- 先通过 `test/ai_lesson_test.dart` 的 `part` 运行新回归。首次修复前上下文组为 `00:01 +1 -23: Some tests failed.`，组件组为 `00:01 +0 -4: Some tests failed.`。后续补充版本、引用、隐私等边界后，再在 `build/m3a/baseline/` 用 `git archive HEAD -- lib` 的代码对照最终 29 项。基线副本仅去掉旧接口不认识的 `credentials` 和 `figurePrivacy` 命名实参，保留断言。S8 在两版均通过。
- 公开会话由 `_FigureChat` 组装，输入经 `TurnInput.prepare`、`TurnHistory.prepare` 和 `runAgent`，在模拟 `HttpClientRequest.add` 读取写出的字节。请求数取 `client.requests.single`。真实组件用 `Answer` 中两个滑块的 `onChanged` 和复选框点击触发重绘。检查位置是请求中的历史，系统手册本来就含语法示例。
- S3 每种问法都测直问及插入“三加四等于几？”一轮后再问。五种自然问法和一组显式提及滑块的阳性对照共 12 项，另有 1 项真实滑块测试。要求 A=3、k=4、峰谷差 6 同时可见，单次读数且无源码及旧峰谷差。问法没有写入生产正则。旧版英文直问漏读数，中文直问在该夹具中会命中已有指代规则，虽附上数值，仍携带初始源码且无最新派生文字。隔一轮后也丢失读数。这里观察的是载荷，无法仅凭载荷推断真机模型答错的唯一原因。
- 没有删除测试。`ai_v2_history_regression_test.dart` 两处原先要求整个出站字段等于 `_figure`，与 S1 互斥。分别在清除当前会话控件后、跨课表工具轮后改为精确等于 `〔图解初始数据，读数3，slider 角度(n) 1–9 初3〕`，两处都新增原消息逐字等于 `_figure` 的断言。其他会话隔离、清空、旧版切换和原有读数 JSON 解码断言保留。

### 修复前

`before-final.log` 中所有失败测试名和期望行、S8 与结尾如下。重复堆栈及超长请求体略去。

````text
00:00 +0 -1: M3A S1 只替换图块，摘要来自展开后的可见数据并逐字节稳定 [E]
  Expected: not contains '```guga'
00:00 +0 -2: M3A S1 超长文本、条件、空图和破损图均有界，示例代码不执行 [E]
  Expected: a value less than or equal to <300>
00:00 +0 -3: M3A S1 版本和正文变化失效，裸图、SVG 和可见循环计数 [E]
  Expected: contains 'circle3'
00:00 +0 -4: M3A S2 七轮四图的完整请求与窗口计数 [E]
  Expected: not contains '```guga'
00:00 +0 -5: M3A S3 隔 0 轮追问 So what's the period now? [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
00:00 +0 -6: M3A S3 隔 1 轮追问 So what's the period now? [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
00:00 +0 -7: M3A S3 隔 0 轮追问 那这时候周期是多少 [E]
  Expected: contains '峰谷差 6'
00:00 +0 -8: M3A S3 隔 1 轮追问 那这时候周期是多少 [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
00:01 +0 -9: M3A S3 隔 0 轮追问 为什么变平了？ [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
00:01 +0 -10: M3A S3 隔 1 轮追问 为什么变平了？ [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
00:01 +0 -11: M3A S3 隔 0 轮追问 峰与峰之间隔多远？ [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
00:01 +0 -12: M3A S3 隔 1 轮追问 峰与峰之间隔多远？ [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
00:01 +0 -13: M3A S3 隔 0 轮追问 How far apart are the peaks? [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
00:01 +0 -14: M3A S3 隔 1 轮追问 How far apart are the peaks? [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
00:01 +0 -15: M3A S3 隔 0 轮追问 With the current slider values, what's the period? [E]
  Expected: contains '峰谷差 6'
00:01 +0 -16: M3A S3 隔 1 轮追问 With the current slider values, what's the period? [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
Expected: contains '峰谷差 6'
00:02 +0 -17: M3A S3 真滑块成功绘制后经 Answer 注册到追问请求 [E]
00:02 +0 -18: M3A S4 同条多图按注册顺序，跨回复新图不借旧值 [E]
  Expected: not contains '"p":3'
Expected: contains '数量 8'
00:03 +0 -19: M3A S4 切换非数值控件只读可见状态，内部变量不进入历史 [E]
00:03 +0 -20: M3A S5 图号、标题或紧邻单图引用只取一份原文 [E]
  Expected: not contains 'bind:value={p}'
00:03 +0 -21: M3A S5 多义、否定、非编辑、冲突或不存在的引用不取源码 [E]
  Expected: not contains 'bind:value'
00:03 +0 -22: M3A S5 直接引用回复正文、无引号标题和紧邻图元，引用本身不能授权编辑 [E]
  Expected: contains '```guga\n'
00:03 +0 -23: M3A S6 明确换题阻断，含糊追问只承接读数 [E]
  Expected: not contains 'Math.sin'
00:03 +0 -24: M3A S7 私密来源、剧情、状态、工具和清空边界不能恢复图 [E]
  Expected: not contains '波形实验'
00:03 +0 -25: M3A S7 无联网服务时保护单次附件片段，同题后轮生成的图也不能带回该片段 [E]
  Expected: not contains '本机专属附件内容编号甲'
00:03 +0 -26: M3A S7 最终内容检查敏感字段、保护值和表达式拼接 [E]
  Expected: not contains '12345678'
00:03 +0 -27: M3A S7 最终序列化后拒绝篡改，接口凭据不随源码或摘要发出 [E]
  Expected: throws <Instance of 'AiEndpointException'>
00:03 +0 -28: M3A S7 窄窗不发送半张或超预算源码，宽窗保留 L1 [E]
  Expected: not contains '<caption>长'
00:03 +0 -28: M3A S8 旧 JSONL 回放与混合消息保留原读数语义
00:03 +1 -28: Some tests failed.
````

S1、S3 的实际值节选如下，略去重复的完整图源。

````text
00:00 +0 -1: M3A S1 只替换图块，摘要来自展开后的可见数据并逐字节稳定 [E]
  Expected: not contains '```guga'
    Actual: '请演示\n'
              '前文\n'
              '```guga\n'
              '{@state A=1}\n'
              '{@state k=2}\n'
              '<card title="波形实验">\n'
              '  <slider label="振幅" min={1} max={5} step={1} bind:value={A}/>\n'
              '  <slider label="频率系数" min={1} max={6} step={1} bind:value={k}/>\n'
              '  <text>峰谷差 {2*A}</text>\n'
              '  <plot x={[-4,4]} y={[-6,6]} curves={[x=>A*Math.sin(k*x),x=>A]} marks={[[0,0,"O"]]}/>\n'
              '</card>\n'
              '```\n'
00:00 +0 -5: M3A S3 隔 0 轮追问 So what's the period now? [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
    Actual: '请演示\n'
     Which: does not contain '{"图1":{"A":3,"k":4}}'
  gap=0
00:00 +0 -7: M3A S3 隔 0 轮追问 那这时候周期是多少 [E]
  Expected: contains '峰谷差 6'
    Actual: '请演示\n'
              '当前图解控件读数（仅供参考）：{"图1":{"A":3,"k":4}}'
     Which: does not contain '峰谷差 6'
00:00 +0 -8: M3A S3 隔 1 轮追问 那这时候周期是多少 [E]
  Expected: contains '{"图1":{"A":3,"k":4}}'
    Actual: '三加四等于几？\n'
              '等于七。'
     Which: does not contain '{"图1":{"A":3,"k":4}}'
  gap=1
````

### 修复后

```text
flutter test --no-pub --reporter expanded test/ai_lesson_test.dart --plain-name M3A --dart-define=M3A_SAMPLE=build/m3a/evidence/after.json
Flutter assets will be downloaded from https://storage.flutter-io.cn. Make sure you trust this source!
00:00 +0: loading E:/AI/guga-wt/m3/test/ai_lesson_test.dart
00:00 +0: M3A S1 只替换图块，摘要来自展开后的可见数据并逐字节稳定
00:00 +1: M3A S1 超长文本、条件、空图和破损图均有界，示例代码不执行
00:00 +2: M3A S1 版本和正文变化失效，裸图、SVG 和可见循环计数
00:00 +3: M3A S2 七轮四图的完整请求与窗口计数
M3A 四图冷读 us n=40 p50=10413 p95=16560
M3A 四图复读 us n=40 p50=28 p95=46
00:01 +4: M3A S3 隔 0 轮追问 So what's the period now?
00:01 +5: M3A S3 隔 1 轮追问 So what's the period now?
00:01 +6: M3A S3 隔 0 轮追问 那这时候周期是多少
00:01 +7: M3A S3 隔 1 轮追问 那这时候周期是多少
00:01 +8: M3A S3 隔 0 轮追问 为什么变平了？
00:01 +9: M3A S3 隔 1 轮追问 为什么变平了？
00:01 +10: M3A S3 隔 0 轮追问 峰与峰之间隔多远？
00:01 +11: M3A S3 隔 1 轮追问 峰与峰之间隔多远？
00:01 +12: M3A S3 隔 0 轮追问 How far apart are the peaks?
00:01 +13: M3A S3 隔 1 轮追问 How far apart are the peaks?
00:01 +14: M3A S3 隔 0 轮追问 With the current slider values, what's the period?
00:01 +15: M3A S3 隔 1 轮追问 With the current slider values, what's the period?
00:01 +16: M3A S3 真滑块成功绘制后经 Answer 注册到追问请求
00:01 +17: M3A S4 同条多图按注册顺序，跨回复新图不借旧值
00:01 +18: M3A S4 切换非数值控件只读可见状态，内部变量不进入历史
00:02 +19: M3A S5 图号、标题或紧邻单图引用只取一份原文
00:02 +20: M3A S5 多义、否定、非编辑、冲突或不存在的引用不取源码
00:02 +21: M3A S5 直接引用回复正文、无引号标题和紧邻图元，引用本身不能授权编辑
00:02 +22: M3A S6 明确换题阻断，含糊追问只承接读数
00:02 +23: M3A S7 私密来源、剧情、状态、工具和清空边界不能恢复图
00:02 +24: M3A S7 无联网服务时保护单次附件片段，同题后轮生成的图也不能带回该片段
00:02 +25: M3A S7 最终内容检查敏感字段、保护值和表达式拼接
00:02 +26: M3A S7 最终序列化后拒绝篡改，接口凭据不随源码或摘要发出
00:02 +27: M3A S7 窄窗不发送半张或超预算源码，宽窗保留 L1
00:02 +28: M3A S8 旧 JSONL 回放与混合消息保留原读数语义
00:02 +29: All tests passed!
```

### S10 离屏截图

用相同尺寸、相同主题和相同绘图数据分别绘制“课”和“表”。读取 `RepaintBoundary.toImage(pixelRatio: 3)`，要求画师登记目标字、截图字节长度一致、红通道不同的像素数大于 40。全量测试使用仓库已有 `assets/fonts/GugaKuaiLe.ttf`。本次另外用系统已有的 `msyh.ttc` 导出修复前后各 8 张 PNG。输出目录预先建好，修复前在基线副本运行并把下方末尾目录换为实际的 `font-before` 路径。

```text
flutter test --no-pub --reporter expanded test/guga_figure_font_test.dart --dart-define=CJK_FONT=C:/Windows/Fonts/msyh.ttc --dart-define=M3A_SCREENSHOTS=build/m3a/evidence/font-after
```

修复前截取各项像素断言与结果，修复后附完整测试输出。

```text
Expected: a value greater than <40>
  Actual: <0>
00:00 +0 -1: M3A S10 plot 同宽汉字离屏截图有不同字形 [E]
Expected: a value greater than <40>
  Actual: <0>
00:01 +0 -2: M3A S10 plane 同宽汉字离屏截图有不同字形 [E]
Expected: a value greater than <40>
  Actual: <0>
00:01 +0 -3: M3A S10 tiles 同宽汉字离屏截图有不同字形 [E]
Expected: a value greater than <40>
  Actual: <0>
00:01 +0 -4: M3A S10 network 同宽汉字离屏截图有不同字形 [E]
00:01 +0 -4: Some tests failed.

Flutter assets will be downloaded from https://storage.flutter-io.cn. Make sure you trust this source!
00:00 +0: loading E:/AI/guga-wt/m3/test/guga_figure_font_test.dart
00:00 +0: M3A S10 plot 同宽汉字离屏截图有不同字形
00:00 +1: M3A S10 plane 同宽汉字离屏截图有不同字形
00:00 +2: M3A S10 tiles 同宽汉字离屏截图有不同字形
00:01 +3: M3A S10 network 同宽汉字离屏截图有不同字形
00:01 +4: All tests passed!
```

从导出的 PNG 复核，末列为同一组件两字截图红通道不同的像素数。

```text
font-before plot (2400, 741) 0
font-before plane (2400, 768) 0
font-before tiles (2400, 144) 0
font-before network (2400, 150) 0
font-after plot (2400, 741) 876
font-after plane (2400, 768) 871
font-after tiles (2400, 144) 871
font-after network (2400, 150) 871
```

## 3. 独立副本检测力

`build/m3a/isolated/` 使用独立文件，先跑未改副本的全部 29 项。逐次只在该副本引入一个错误。按路径排序，将每个 `lib/` 和 `test/` 文件的相对路径、NUL 和文件 SHA-256 二进制摘要串联再算 SHA-256。修改前核对副本和工作区，确认文件不共享，结束时按原字节复原并双向核对。以下是 `checksums.log` 的执行记录。各失败都包含测试期望与实际值，已排除编译失败。

|故障|修改内容|测试结果|
|---|---|---|
|`keep-source`|每个图块原样传递|S1 三项失败|
|`prior-only`|登记后仍要求 `_priorTurn` 命中才能传读数|S3 十一项失败，两项显式滑块对照通过|
|`all-sources`|匹配到一张时带上所有旧图源码|S5 两项失败，一项通过|
|`clock`|在每段加入当前微秒数|S1 重新载入后字节比对失败，其余两项通过|

```text
original lib+test SHA256 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb
control exit 0 errors 0 00:03 +29: All tests passed!
keep-source before 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb
lib\features\ai\generative_ui\figure_context.dart initial bb43437479e1d2d6e62e7a3fe8cf5cfef948f0e40929bea20dc41c9d5480eb2f modified 88fa253bebc1744fa3ae922eabb2ad835c64c3298f9a24ef4611e3eef0e2fc2f
modified tree 81eb564a070545afeced387442e4a422aa1b15f71ce5ceb88d7ee8fadf0b32cc
keep-source exit 3221225480 errors 3 00:00 +0 -3: Some tests failed.
    00:00 +0 -1: M3A S1 只替换图块，摘要来自展开后的可见数据并逐字节稳定 [E]
restored 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb workspace 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb
prior-only before 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb
lib\features\ai\turn_history.dart initial bbe36cb829ae144ba33e1f71c26e126c59efd090803eadc66dc7e9c5922f5a3a modified a8ae56bd24ea097edfad4f4156438b06688600e252464ed82a1c33704c992781
lib\features\ai\turn_shape.dart initial 23006a80b9fdd0ec10079a2df27f8739ca1a5dad96b3d71e611881ff876a45f5 modified dbec8591a74de9066548f28168feecfea33be852d493a54c776083eb6326528a
modified tree 677434826f6149bb759c02d2f641434dc77229e939f60d922ca4e443c3cccf89
prior-only exit 3221225480 errors 11 00:01 +2 -11: Some tests failed.
    00:00 +0 -1: M3A S3 隔 0 轮追问 So what's the period now? [E]
restored 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb workspace 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb
all-sources before 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb
lib\features\ai\generative_ui\figure_context.dart initial bb43437479e1d2d6e62e7a3fe8cf5cfef948f0e40929bea20dc41c9d5480eb2f modified 8943887802796dd9f5dd8f826f01d0ae1948b01aa21064ba6a52c90b2bfeed58
modified tree b9eb8c2343f5e0c2c929557194339c54f471795f3828077426d7b503674feda6
all-sources exit 3221225480 errors 2 00:01 +1 -2: Some tests failed.
    00:00 +0 -1: M3A S5 图号、标题或紧邻单图引用只取一份原文 [E]
restored 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb workspace 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb
clock before 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb
lib\features\ai\generative_ui\figure_context.dart initial bb43437479e1d2d6e62e7a3fe8cf5cfef948f0e40929bea20dc41c9d5480eb2f modified 66ca4b8425706128d67913befac6b45f852adaf0bc718cd9461976505c53bef5
modified tree 0fb86652dc919648067420d0ad9b65674e2e5014abf03c44806fad9f6ab6400e
clock exit 3221225480 errors 1 00:01 +2 -1: Some tests failed.
    00:01 +0 -1: M3A S1 只替换图块，摘要来自展开后的可见数据并逐字节稳定 [E]
restored 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb workspace 612aee76589f1ca4687c1cb5a213e3f8ee369341af76ed6a970cd833ecf533fb
```

`prior-only.log` 中的阳性对照和计数如下。

```text
00:00 +0 -10: M3A S3 隔 0 轮追问 With the current slider values, what's the period?
00:00 +1 -10: M3A S3 隔 1 轮追问 With the current slider values, what's the period?
00:01 +2 -11: Some tests failed.
```

## 4. S9 工程结果

|检查|M2-B 基线|本次|退出码|
|---|---|---|---|
|静态分析|无问题|无问题|0|
|商店版|964 通过，2 跳过|997 通过，2 跳过|0|
|完整版|1064 通过|1097 通过|0|

两版均净增 33 项。命令与末行原始结果如下，完整运行记录在 `analyze.log`、`store.log`、`full.log`。

```text
flutter analyze --no-pub
Analyzing m3...
No issues found! (ran in 39.9s)

flutter test --no-pub --reporter expanded
00:55 +997 ~2: All tests passed!

flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
01:13 +1097: All tests passed!
```

## 5. S2 逐轮输入与等待

### 七轮公开会话

样本直接定义在 [S2 测试](../../test/ai_figure_history.dart) 中。四张图依次是可调波形、120 点曲线、10 × 12 观测矩阵、15 节点 14 条边的树。点列用 `(i*i + 17*i) % 97` 生成，矩阵复用这 120 个值，树按 `(i-1) ~/ 2` 指向父节点。各轮留全历史，32K 窗口，每轮恰好写出一次请求。前后逐轮断言系统消息、工具定义、当轮用户消息相同，消息总数同为轮号的两倍。

|轮|当轮问题|已有图数|完整输入，前 → 后|减少|仅历史，前 → 后|应用窗口估算，前 → 后|
|---:|---|---:|---:|---:|---:|---:|
|1|请画波形并给出参数。|0|9260 → 9260|0|1 → 1|5756 → 5756|
|2|再画一张采样记录。|1|9484 → 9406|78|230 → 152|5876 → 5839|
|3|那两组数据如何比较？|2|10091 → 9502|589|828 → 239|6188 → 5896|
|4|再把观测结果排成表。|2|10157 → 9568|589|896 → 307|6230 → 5938|
|5|再用树表示分组关系。|3|10500 → 9690|810|1241 → 431|6385 → 6006|
|6|那些分支共有几层？|4|10754 → 9795|959|1495 → 536|6514 → 6068|
|7|帮我概括要点。|4|10803 → 9844|959|1550 → 591|6550 → 6104|

七轮完整请求共 71,049 → 67,065，少 3,984 个 token（5.61%）。首轮没有旧图，输入持平。末轮完整请求少 8.88%，历史少 61.87%。长的固定手册占比很高，短图的净收益有限，不能据此推断任意会话的节省比例。

实际出站 JSON 来自 `M3A_SAMPLE` 指定的文件，旧版在相同测试入口把结果写入 `before.json`。将完整对象和 `messages[1:-1]` 分别用 `json.dumps(ensure_ascii=False, separators=(',', ':'))` 紧凑序列化，再计 `len(enc.encode_ordinary(text))`。空数组 `[]` 占 1 个 token。采用本机已有 GPT-2 BPE 表（50,256 项，`r50k_pat_str` 模式），便于离线复算。另按仓库 `estimateTokens` 口径估算 `[messages, tools]`，ASCII 权重 1，其他字符 5，合计除 4 向上取整。两组都没有服务商计费含义。未取得在线分词表，未向真实模型发样本。

```text
gpt2.tiktoken 306cd27f03c1a714eca7108e03d66b7dc042abe8c258b44c199a7ed9838dd930 tiktoken 0.12.0
round, BPE-JSON-before, BPE-JSON-after, history-before, history-after, estimated-window-before, estimated-window-after
1,9260,9260,1,1,5756,5756
2,9484,9406,230,152,5876,5839
3,10091,9502,828,239,6188,5896
4,10157,9568,896,307,6230,5938
5,10500,9690,1241,431,6385,6006
6,10754,9795,1495,536,6514,6068
7,10803,9844,1550,591,6550,6104
sum 71049 67065
```

### 本机耗时

Windows 的 `flutter test` 环境，单位均为微秒。S2 对四图会话重新构造消息后计时读取 `ChatSession.context`，首次样本预热后保留 40 次。单项计时在同一公开会话上预热 10 次后取 100 次。测量期间无网络等待。单项独立计时，分位数不能直接相加视作端到端分位数。

|阶段|基线 p50 / p95|本次 p50 / p95|说明|
|---|---:|---:|---|
|四图旧存档首次读取|63 / 103|10,413 / 16,560|首次解析、求值及出站组装，中位增加 10.35 ms|
|同一存档再次读取|60 / 78|28 / 46|首帧缓存命中，单次观测差值受测量噪声影响|
|四个已求值首帧提取摘要|无|76 / 134|正常交付复用 M1 首帧，此项不包含原有求值|
|登记一次交互|无此帧投影|38 / 89|用波形图已求值的 A=3、k=4 帧，包含恢复状态保存|
|四图已缓存，`TurnHistory.prepare`|64 / 195|178 / 297|含本轮过滤和历史组装，中位增加 114 µs|
|核对完整末轮载荷|无|119 / 270|仅有需核对图解历史时增加这次核对|

```text
M3A 四图冷读 us n=40 p50=63 p95=103
M3A 四图复读 us n=40 p50=60 p95=78
prepare warm four-figure chat n=100 p50=64us p95=195us
00:00 +1: All tests passed!

M3A 四图冷读 us n=40 p50=10413 p95=16560
M3A 四图复读 us n=40 p50=28 p95=46
project four first frames n=100 p50=76us p95=134us
register one interaction n=100 p50=38us p95=89us
prepare warm four-figure chat n=100 p50=178us p95=297us
review full outgoing payload n=100 p50=119us p95=270us
00:00 +1: All tests passed!
```

- 普通问答增加 0 次模型请求、0 次工具请求、0 次额外网络往返，无新增固定延迟或定时器。离线测试未测首字或模型完整作答时间。
- 首帧投影遍历已展开节点和列出的图形数据。未缓存的旧消息另付受既有语言上限约束的解析与求值成本。普通历史组装沿消息顺序处理，注册表最多反查 32 项。明确编辑时按候选图匹配标题、图号及引用，多条引用会重复扫描候选。实际写出前多一次按载荷长度增长的 JSON 解码和历史顺序比对。内存增加消息级图块缓存、有限帧状态、批准的历史字段引用及临时解码对象。无新依赖、字体资源或存储迁移。

## 6. 边界与未验证项

- 未做真机、真实服务商、真实计费或私有评测。离屏截图能检验所选字体的字形差异。真实设备的字形、手势、长对话帧耗时与模型是否采纳状态仍需监督方复核。真机复查可让图展示 `A sin(kx)`，设 A=3、k=4，直接追问和隔一轮再问都应按 k=4 得到周期 π/2。再明确换题，检查新回答是否与旧图无关。
- 当前消息协议没有独立“修改此图”按钮或带回复 ID 的引用字段。只使用现有输入能提供的定位线索。自然语言换题与编辑识别有边界。相同标题、无法唯一定位、越过可回溯范围或窗口太窄时，目标原文可能不可用。图号以可回溯话题为准，中文单字序号和英文序数词支持一至十。
- 摘要有容量上限，不保证包含全部标注、长表格、表达式或数学关系。若公式只存在图源内，单凭摘要和读数未必能还原。交互帧留在本机内存，清空、淘汰或重启后只能从初值重新开始。旧存档首次求值是同步工作，密集图表可能影响首帧。未改 M3-B 记忆系统和行内公式。
- 临时目录为忽略的 `build/m3a/`。其中 `flutter/` 是 SDK 副本，`baseline/` 为旧版，`isolated/` 为已复原的检测力副本，`probe/`、`tokens/`、`verify.py`、`count.py` 用于本地复核。`evidence/` 存放完整日志、前后 JSON 和 `font-before/`、`font-after/` 下的 PNG。上述临时文件均未列入提交范围。

## 返工 1

2026-12-17 · 监督方真机复现 · 基线 `e2999e071a727ea3418a14a2d751ea77cdd92a5c`。本节更新前文 S3、S6 的换题边界。使用公开样本和模拟 HTTP 响应，尚未在小米 14 或真实模型上复测。

### 复现与修复

原回归用 `So what's the period now?`，其中的直撇号不符合 `_nominal`。真机输入 `So what is the period now?` 的问号被 `subject` 去掉后，纯字母和空格通过了题名检查。`What is …` 还会命中 `_prefix`。两条路径都能使 `startsTopic` 为真，截掉原问题和整张图。

- [TurnShape](../../lib/features/ai/turn_shape.dart) 在去标点、去讲解前缀前检查英文疑问词、助动词、句首承接词和问号，覆盖中文的“那、那么、所以、然后”。保留中文裸题名带问号的既有行为。显式换题优先，也阻止相邻讲解带入上一题名。`_priorTurn` 未改动。
- [TurnDecision.resolve](../../lib/features/ai/turn_decision.dart) 只在自由对话推断题名，其他技能也响应明确换题。[TurnAnswer](../../lib/features/ai/turn_answer.dart) 保留跨轮换题标记，业务请求不会仅因此获得讲解标记。工具权限未变。
- [TurnHistory.prepare](../../lib/features/ai/turn_history.dart) 对推断的新题仍截断普通历史。若[注册表](../../lib/features/ai/generative_ui/state.dart)有真实交互，在同一会话、场景和清空边界内寻找最近带图回复的最后操作帧。只把这一图的摘要与读数插入历史。旧问答、同条回复其他图、源码与记忆召回不随之恢复。明确换题、新图未操作或来源受限时没有这项兜底。
- [HistoryFigure.checkedSummary](../../lib/features/ai/generative_ui/figure_context.dart) 让兜底复用首帧及实际显示内容审查，包含更早附件的保护值。仍由原有窗口选取和最终载荷校验把关。无额外模型或工具请求、网络往返、定时等待。推测新题且注册表有帧时增加本地回溯，最多加入一段 300 个 UTF-16 码元的历史。窗口不足时仍可裁去该段。

### 真实入口及旧版失败

[测试入口](../../test/ai_lesson_test.dart) 引入 [ai_figure_history.dart](../../test/ai_figure_history.dart)。每种问法均经 `TurnInput.prepare → TurnDecision.resolve → TurnHistory.prepare → runAgent → HttpClientRequest.add`。完整版另用 `AssistantPage` 的输入框和发送按钮，收到 `plot` 后实际拖动两个滑块，待页面显示 `T≈2.33` 后直问或隔一轮再问。检查已写出的消息中 A、k、派生读数、原始问题与公式同时保留，且无初始周期或旧图源码。

先在原工作区运行首批 20 项，结果为 `00:04 +7 -13: Some tests failed.`。随后增加跨技能明确换题断言和更早附件用例。用 `git archive` 导出的基线 `lib/` 和最终相同的 21 项测试复跑。以下为 `before.log` 中的失败测试名、部分断言和末行。空串表示请求历史区为空。

```text
00:00 +0 -1: M3A 返工1 S3 真实决策到请求体，隔 0 轮 So what is the period now? [E]
  Expected: contains 'T≈2.33'
    Actual: ''
00:00 +1 -2: M3A 返工1 S3 真实决策到请求体，隔 0 轮 What is the max slope now? [E]
  Expected: contains 'T≈2.33'
    Actual: ''
00:00 +1 -3: M3A 返工1 S3 真实决策到请求体，隔 0 轮 And the amplitude? [E]
  Expected: contains 'T≈2.33'
    Actual: ''
Expected: contains 'T≈2.33'
  Actual: ''
00:03 +3 -4: M3A 返工1 S3 聊天页拖动两个滑块，隔 0 轮 So what is the period now? [E]
00:03 +3 -5: M3A 返工1 S3 真实决策到请求体，隔 1 轮 So what is the period now? [E]
  Expected: contains 'T≈2.33'
    Actual: ''
00:03 +4 -6: M3A 返工1 S3 真实决策到请求体，隔 1 轮 What is the max slope now? [E]
  Expected: contains 'T≈2.33'
    Actual: ''
00:04 +4 -7: M3A 返工1 S3 真实决策到请求体，隔 1 轮 And the amplitude? [E]
  Expected: contains 'T≈2.33'
    Actual: ''
Expected: contains 'T≈2.33'
  Actual: ''
00:06 +6 -8: M3A 返工1 S3 聊天页拖动两个滑块，隔 1 轮 So what is the period now? [E]
00:06 +6 -9: M3A 返工1 S3 疑问结构、承接词与独立题名分开判定 [E]
  Expected: false
00:06 +6 -10: M3A 返工1 S6 推测新题只传最后操作图的摘要与读数 Binary search [E]
  Expected: contains 'T≈2.33'
    Actual: ''
00:06 +6 -11: M3A 返工1 S6 推测新题只传最后操作图的摘要与读数 Explain binary search [E]
  Expected: contains 'T≈2.33'
    Actual: ''
00:06 +6 -12: M3A 返工1 S6 推测新题只传最后操作图的摘要与读数 二分查找 [E]
  Expected: contains 'T≈2.33'
    Actual: ''
00:06 +6 -13: M3A 返工1 S6 仅真实交互可兜底，明确切换与新图阻断 [E]
  Expected: empty
  换个话题，明天有什么课
00:06 +6 -14: M3A 返工1 S7 兜底仍检查保护值、载荷篡改与私密轮次 [E]
  Expected: throws <Instance of 'AiEndpointException'>
00:06 +7 -14: Some tests failed.
```

### 修复后原始输出

```text
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded test/ai_lesson_test.dart --plain-name "M3A 返工1"
Flutter assets will be downloaded from https://storage.flutter-io.cn. Make sure you trust this source!
00:00 +0: loading E:/AI/guga-wt/m3/test/ai_lesson_test.dart
00:00 +0: M3A 返工1 S3 真实决策到请求体，隔 0 轮 So what is the period now?
00:00 +1: M3A 返工1 S3 真实决策到请求体，隔 0 轮 So what's the period now?
00:00 +2: M3A 返工1 S3 真实决策到请求体，隔 0 轮 What is the max slope now?
00:00 +3: M3A 返工1 S3 真实决策到请求体，隔 0 轮 And the amplitude?
00:00 +4: M3A 返工1 S3 真实决策到请求体，隔 0 轮 Why did it get flatter?
00:00 +5: M3A 返工1 S3 真实决策到请求体，隔 0 轮 那这时候周期是多少
00:00 +6: M3A 返工1 S3 聊天页拖动两个滑块，隔 0 轮 So what is the period now?
[GugaDecision] request #1 system=10558 messages=11100 schemas=3047
[GugaDecision] {"skill":"free","newTopic":true,"systemChars":10558,"messagesChars":11100,"schemasChars":3047,"repairChars":0,"calls":1,"status":"completed"}
[GugaDecision] request #1 system=10694 messages=11467 schemas=3047
[GugaDecision] {"skill":"free","newTopic":false,"systemChars":10694,"messagesChars":11467,"schemasChars":3047,"repairChars":0,"calls":1,"status":"completed"}
00:02 +7: M3A 返工1 S3 真实决策到请求体，隔 1 轮 So what is the period now?
00:02 +8: M3A 返工1 S3 真实决策到请求体，隔 1 轮 So what's the period now?
00:02 +9: M3A 返工1 S3 真实决策到请求体，隔 1 轮 What is the max slope now?
00:02 +10: M3A 返工1 S3 真实决策到请求体，隔 1 轮 And the amplitude?
00:02 +11: M3A 返工1 S3 真实决策到请求体，隔 1 轮 Why did it get flatter?
00:02 +12: M3A 返工1 S3 真实决策到请求体，隔 1 轮 那这时候周期是多少
00:02 +13: M3A 返工1 S3 聊天页拖动两个滑块，隔 1 轮 So what is the period now?
[GugaDecision] request #1 system=10558 messages=11100 schemas=3047
[GugaDecision] {"skill":"free","newTopic":true,"systemChars":10558,"messagesChars":11100,"schemasChars":3047,"repairChars":0,"calls":1,"status":"completed"}
[GugaDecision] request #1 system=10694 messages=11448 schemas=3047
[GugaDecision] {"skill":"free","newTopic":false,"systemChars":10694,"messagesChars":11448,"schemasChars":3047,"repairChars":0,"calls":1,"status":"completed"}
[GugaDecision] request #1 system=10694 messages=11539 schemas=3047
[GugaDecision] {"skill":"free","newTopic":false,"systemChars":10694,"messagesChars":11539,"schemasChars":3047,"repairChars":0,"calls":1,"status":"completed"}
00:03 +14: M3A 返工1 S3 疑问结构、承接词与独立题名分开判定
00:03 +15: M3A 返工1 S6 推测新题只传最后操作图的摘要与读数 Binary search
00:03 +16: M3A 返工1 S6 推测新题只传最后操作图的摘要与读数 Explain binary search
00:03 +17: M3A 返工1 S6 推测新题只传最后操作图的摘要与读数 二分查找
00:03 +18: M3A 返工1 S6 仅真实交互可兜底，明确切换与新图阻断
00:03 +19: M3A 返工1 S7 兜底仍检查保护值、载荷篡改与私密轮次
00:03 +20: M3A 返工1 S7 兜底不得带回更早附件里的片段
00:03 +21: All tests passed!
```

在独立副本中额外打印测试端截获的 `messages.skip(1)`，省去系统手册。`UI` 后的数字表示中间无图问答的轮数。`TITLE` 是推测新题，`SWITCH` 是明确换题。输出取自 `capture.log`。

```text
UI 0 [{"role":"user","content":"Explain how the amplitude A and frequency k affect y=A*sin(kx), with sliders."},{"role":"assistant","content":"〔提问时的图解状态，仅供参考，Sine wave，slider Amplitude(A) 0.5–2 初1，slider Frequency(k) 0.5–2.7 初1，T≈2.33，plot1，曲线1，当前图解控件读数〕{\"图1\":{\"A\":2.0,\"k\":2.7}}"},{"role":"user","content":"So what is the period now?"}]
UI 1 [{"role":"user","content":"Explain how the amplitude A and frequency k affect y=A*sin(kx), with sliders."},{"role":"assistant","content":"〔提问时的图解状态，仅供参考，Sine wave，slider Amplitude(A) 0.5–2 初1，slider Frequency(k) 0.5–2.7 初1，T≈2.33，plot1，曲线1，当前图解控件读数〕{\"图1\":{\"A\":2.0,\"k\":2.7}}"},{"role":"user","content":"三加四等于几？"},{"role":"assistant","content":"七。"},{"role":"user","content":"So what is the period now?"}]
TITLE [{"role":"assistant","content":"〔提问时的图解状态，仅供参考，Sine wave，slider Amplitude(A) 0.5–2 初1，slider Frequency(k) 0.5–2.7 初1，T≈2.33，plot1，曲线1，当前图解控件读数〕{\"图1\":{\"A\":2,\"k\":2.7}}"},{"role":"user","content":"Binary search"}]
TITLE [{"role":"assistant","content":"〔提问时的图解状态，仅供参考，Sine wave，slider Amplitude(A) 0.5–2 初1，slider Frequency(k) 0.5–2.7 初1，T≈2.33，plot1，曲线1，当前图解控件读数〕{\"图1\":{\"A\":2,\"k\":2.7}}"},{"role":"user","content":"Explain binary search"}]
TITLE [{"role":"assistant","content":"〔提问时的图解状态，仅供参考，Sine wave，slider Amplitude(A) 0.5–2 初1，slider Frequency(k) 0.5–2.7 初1，T≈2.33，plot1，曲线1，当前图解控件读数〕{\"图1\":{\"A\":2,\"k\":2.7}}"},{"role":"user","content":"二分查找"}]
SWITCH 换个话题，讲讲光合作用 [{"role":"user","content":"换个话题，讲讲光合作用"}]
SWITCH Switch topics: what is next? [{"role":"user","content":"Switch topics: what is next?"}]
SWITCH 换个话题，明天有什么课 [{"role":"user","content":"换个话题，明天有什么课"}]
```

### 检测力与复原

在 `build/m3a-r1/isolated/` 独立文件上先跑同一组对照。第一次恢复基线的英文判定，保留中文判定、明确换题与读数兜底。两条真实聊天页测试和六条请求体测试都检出原问题丢失，另有一条句法测试失败。第二次仅禁用推测新题时的读数回溯，三个题名用例和载荷篡改用例失败。修改前与每次按原字节复原后，按第 3 节方法核对整个 `lib/` 和 `test/`。

```text
original lib+test SHA256 862b7cebdcb7e5903887344058fe3da83bd6daa5c7b78e06db096260d101bb3e
control exit 0 errors 0 00:04 +21: All tests passed!
old-english lib/features/ai/turn_shape.dart initial 99c19b55029e786bbafb0726baa0916452a997659f9fe527e4cf55b006bbf6b2 changed 9a2259c9a3167a497074cee60e9e0c15ce3d76fc4c0698f9b963316e07543fb0
modified tree 7f8b2709e823938415c59e75a0124bee7ae9dcd034868f0f9f74b6b0d9335c67
old-english exit 3221225480 errors 9 00:03 +12 -9: Some tests failed.
  00:02 +3 -4: M3A 返工1 S3 聊天页拖动两个滑块，隔 0 轮 So what is the period now? [E]
restored 862b7cebdcb7e5903887344058fe3da83bd6daa5c7b78e06db096260d101bb3e workspace 862b7cebdcb7e5903887344058fe3da83bd6daa5c7b78e06db096260d101bb3e
no-fallback lib/features/ai/turn_history.dart initial 791c2e1c469a4359d31c7a34843eaff7a777a6d2ed421dc6fed7a14c8a0a6c94 changed c1bc673d84304207b93acc2002f9ae655dc85e3354383ebc200579373b58a36b
modified tree 27eff7b687bb84c19ff7822cf70bfd45b9cdd9e0a363ef8bcff59a471ac99f48
no-fallback exit 3221225480 errors 4 00:03 +17 -4: Some tests failed.
  00:03 +15 -1: M3A 返工1 S6 推测新题只传最后操作图的摘要与读数 Binary search [E]
restored 862b7cebdcb7e5903887344058fe3da83bd6daa5c7b78e06db096260d101bb3e workspace 862b7cebdcb7e5903887344058fe3da83bd6daa5c7b78e06db096260d101bb3e
```

第一次破坏的实际差异如下。读数已经由兜底补回，错误截断首轮用户问题仍会触发失败。

```text
00:00 +0 -1: M3A 返工1 S3 真实决策到请求体，隔 0 轮 So what is the period now? [E]
  Expected: {
              'role': 'user',
              'content': 'Explain how the amplitude A and frequency k affect y=A*sin(kx), with sliders.'
            }
    Actual: {
              'role': 'assistant',
              'content': '〔提问时的图解状态，仅供参考，Sine wave，slider Amplitude(A) 0.5–2 初1，slider Frequency(k) 0.5–2.7 初1，T≈2.33，plot1，曲线1，当前图解控件读数〕{"图1":{"A":2,"k":2.7}}'
            }
     Which: at location ['role'] is 'assistant' instead of 'user'
```

### 旧断言登记与讲解回归

没有删除测试。两处旧断言曾将“介绍二分查找”视作必须去掉读数的明确切换。按本次裁定，保留同一输入并检查当前值，新增“换个话题，介绍二分查找”要求历史为空。继续检查无旧图源码和本机原文不变。

- `ai_figure_history.dart` 的 S6 保留其他中英文明确换题用例和已发生换题后的回溯边界。
- [ai_v2_history_regression_test.dart](../../test/ai_v2_history_regression_test.dart) 的“连续两次追问沿用同一张图的读数，但新话题不携带”更名为“连续两次追问沿用同一张图的读数，明确换题不携带”。兜底后固定下标 1 指向本轮问题，因此改按助手角色取历史。修正取值后，旧断言的冲突可复现。

```text
00:04 +42 -1: M3A S6 明确换题阻断，含糊追问只承接读数 [E]
  Expected: not contains '{"图1":{"A":3,"k":4}}'
    Actual: '〔提问时的图解状态，仅供参考，波形实验，slider 振幅(A) 1–5 初1，slider 频率系数(k) 1–6 初2，峰谷差 6，plot1，曲线2，标注点1，当前图解控件读数〕{"图1":{"A":3,"k":4}}'

00:00 +0 -1: 追问只读取当前图解 连续两次追问沿用同一张图的读数，但新话题不携带 [E]
  Expected: not contains '{"图1":{"n":7}}'
    Actual: '〔提问时的图解状态，仅供参考，读数7，slider 角度(n) 1–9 初3，当前图解控件读数〕{"图1":{"n":7}}'
```

完整版额外串行回归，节选单知识点、话题延续、相邻讲解链接和隔离检查。

```text
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded --concurrency=1 test/ai_lesson_topic_test.dart test/ai_availability_test.dart test/ai_v2_history_regression_test.dart test/ai_lesson_test.dart
00:00 +0: E:/AI/guga-wt/m3/test/ai_lesson_topic_test.dart: 只读取相邻、同会话且尚未被压缩的独立讲解
00:00 +2: E:/AI/guga-wt/m3/test/ai_lesson_topic_test.dart: 只在连续讲解的原始题名上衔接，不跨失败、业务或压缩边界回找
00:01 +7: E:/AI/guga-wt/m3/test/ai_availability_test.dart: 独立题名和指代追问分开处理，简答、纯代码不强求长推导
00:06 +16: E:/AI/guga-wt/m3/test/ai_v2_history_regression_test.dart: 追问只读取当前图解 连续两次追问沿用同一张图的读数，明确换题不携带
00:26 +131: E:/AI/guga-wt/m3/test/ai_lesson_test.dart: 新题后句指代本句变量时隔离旧图，明确追问当前控件则保留新参数
00:34 +153: E:/AI/guga-wt/m3/test/ai_lesson_test.dart: 混排题名经连续短追问仍只把当前概念带给下一题
00:35 +155: E:/AI/guga-wt/m3/test/ai_lesson_test.dart: 相邻教学只在首个实际请求带前一题名，下一次追问仍从本题开始
00:36 +156: E:/AI/guga-wt/m3/test/ai_lesson_test.dart: 相邻教学遇到个人资料、指令、旧数据或业务轮次时不传题名
00:36 +157: E:/AI/guga-wt/m3/test/ai_lesson_test.dart: 正式入口跨学科短标题按当前问题组织上下文，指代追问保留最近一轮
00:47 +200: E:/AI/guga-wt/m3/test/ai_lesson_test.dart: 同一会话从日程切换到独立知识题，首轮使用同一手册，追问保留该题
00:53 +217: All tests passed!
```

### 工程检查与临时文件

三条命令退出码均为 0。商店版从 997 通过、2 跳过增至 1016 通过、2 跳过。完整版从 1097 增至 1118，多出两个仅在内置聊天可用时运行的页面测试。

```text
flutter analyze --no-pub
Analyzing m3...
No issues found! (ran in 71.1s)

flutter test --no-pub --reporter expanded
01:15 +1016 ~2: All tests passed!

flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
01:13 +1118: All tests passed!
```

本次临时文件均在忽略目录 `build/m3a-r1/`。`flutter/` 为 SDK 副本。首次静态分析因副本缺少 `dev/` 中止，补齐后重跑，初次日志也已移入 `evidence/`。`baseline/` 为基线副本，`isolated/` 为已复原副本，`verify.py` 和 `capture.py` 为复核脚本。`evidence/` 保留完整测试、检测力、出站消息节选和工程日志。
