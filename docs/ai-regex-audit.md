# AI 自然语言正则清单

基线为 `ag/work` 与 `main` 的共同提交 `2f0d4b1`，行号相对 `lib/features/ai/`，指向本单改动前的正则构造处。按正则计数，同一正则有多处调用时按影响最重的路径归类。名称含所在方法或用途，便于查找内联匹配。后果与补救能力描述基线行为。

共 313 条，其中权限隐私安全 91 条，确定性解析 87 条，语义判断-只加提示 14 条，语义判断-会拿走能力或改结果 121 条。

范围包括直接匹配原话、回答，以及在引用、摘要、记忆、历史检索和工具回复中继续处理这些文本的规则。只加提示包括预取和候选排序。纯格式校验、渲染语法、传输协议、供应商报错和只读配置值的匹配不计入。表内标为保留的权限检查仍由客户端执行。

- AG-2b 已解除题名、重复主题、指代和追问推断对历史起点的影响。表中“AG-2b 已改”沿用基线分类和当时的风险描述。普通历史保留可见问答，由模型判断相关性。新输入只有原有的明确换题指令 `switchesTopic` 能写入换题标记，旧回答的 `startsTopic` 不划分历史。明确换题与场景边界同样约束后续压缩，授权回查仍遵循独立的访问下限。
- 题名仍可用于讲解提示和诊断，指代仍可为记忆检索补充近期问题。长历史选窗只按消息数、大小与预算启动。图解原件和操作帧默认限于紧邻回答，定位更早的图解仍需通过来源与版本检查。
- 本单改的是 `FigureEdit.requested / continues` 对紧邻原件的限制，以及 `FigureEdit.allowsRemoval` 在 `agent_reply.dart` 触发的结构修复。表内相关分句规则标为本单改，表示解除这两处依赖。向前定位更早图解仍可使用这些规则。

| 文件:行 | 名称 | 决定了什么 | 类别 | 不命中/误命中时的后果 | 模型能否自己补救 | 处置 |
| --- | --- | --- | --- | --- | --- | --- |
| agent.dart:166 | 附件行 | 无决策快照时识别合并附件 | 权限隐私安全 | 普通正文被按素材处理 | 不能越过本机检查 | 保留 |
| agent_context.dart:100 | 图片掩码 | 移除历史内嵌图片数据 | 权限隐私安全 | 图片载荷进入文本上下文 | 不能越过本机检查 | 保留 |
| components/availability_binding.dart:64 | 时长空白 | 归一化最短连续时间 | 确定性解析 | 输入时长被拆开 | 不能更改解析值 | 保留 |
| components/availability_binding.dart:65 | 最短时长 | 提取中英文时长及半小时 | 确定性解析 | 错用模型值或覆盖正确门槛 | 不能更改解析值 | 保留 |
| components/availability_binding.dart:69 | 半小时 | 识别无整数的半小时 | 确定性解析 | 门槛不等于30分钟 | 不能更改解析值 | 保留 |
| components/availability_binding.dart:95 | 附加分钟 | 小时后累加分钟 | 确定性解析 | 零头丢失 | 不能更改解析值 | 保留 |
| context_request.dart:67 | basis·控制字符 | 拒绝含隐藏字符的用户引文依据 | 权限隐私安全 | 隐藏文本干扰授权 | 不能越过本机检查 | 保留 |
| generative_ui/lang/delivery_text.dart:16 | _target | 核对图号、状态、操作和下图指引并改写缺失引用 | 语义判断-会拿走能力或改结果 | 错改普通句或保留失效指引 | 不能改宿主处理 | 以后 |
| generative_ui/lang/delivery_text.dart:28 | check·分段 | 跳过行内代码且逐句重置图号 | 确定性解析 | 引用检查串句或误入代码 | 不能更改解析值 | 保留 |
| generative_ui/lang/repair.dart:229 | _trailingProse | 区分未闭合图后的正文与源码 | 确定性解析 | 正文丢失或夹进修复材料 | 不能更改解析值 | 保留 |
| generative_ui/lookup_anchor.dart:40 | _binary | 选二分方法并校验工具或回放参数 | 语义判断-会拿走能力或改结果 | 选错算法或拒绝有效参数 | 不能改宿主处理 | 以后 |
| generative_ui/lookup_anchor.dart:44 | _linear | 选线性方法并校验工具或回放参数 | 语义判断-会拿走能力或改结果 | 方法错配或丢失承接 | 不能改宿主处理 | 以后 |
| generative_ui/lookup_anchor.dart:48 | _arrays | 识别唯一整数序列 | 确定性解析 | 取错输入或放弃核验 | 不能更改解析值 | 保留 |
| generative_ui/lookup_anchor.dart:51 | _targets | 识别查找目标值 | 确定性解析 | 旧目标残留或参数被拒 | 不能更改解析值 | 保留 |
| generative_ui/lookup_anchor.dart:55 | _base | 解析起始下标 | 确定性解析 | 显示或校验基准错位 | 不能更改解析值 | 保留 |
| generative_ui/lookup_anchor.dart:65 | _change | 解析追问里独立替换值 | 确定性解析 | 替错目标或漏掉改值 | 不能更改解析值 | 保留 |
| generative_ui/lookup_anchor.dart:69 | _unsupported | 特殊命中约定排除自动承接 | 语义判断-会拿走能力或改结果 | 放弃可用参数或接受错误约定 | 不能改宿主处理 | 以后 |
| generative_ui/lookup_anchor.dart:76 | followUp·括号 | 发现新序列时停用旧锚点 | 确定性解析 | 非数组括号也可能打断追问 | 不能更改解析值 | 保留 |
| generative_ui/lookup_anchor.dart:78 | followUp·换例 | 新例子不沿用旧序列 | 语义判断-会拿走能力或改结果 | 串用旧参数或丢上下文 | 不能改宿主处理 | 以后 |
| generative_ui/lookup_anchor.dart:93 | followUp·步骤 | 无新目标时识别当前步骤追问 | 语义判断-会拿走能力或改结果 | 讲解缺少当前轨迹 | 不能改宿主处理 | 以后 |
| generative_ui/lookup_anchor.dart:104 | followUp·残余动作 | 未解出的替换停止承接 | 语义判断-会拿走能力或改结果 | 误丢原输入或复用旧值 | 不能改宿主处理 | 以后 |
| generative_ui/lookup_anchor.dart:106 | followUp·残余数字 | 附加数字视为歧义 | 确定性解析 | 数字被错当单一目标 | 不能更改解析值 | 保留 |
| generative_ui/lookup_anchor.dart:107 | followUp·残余赋值 | 拒绝未完整解析的目标或下标 | 确定性解析 | 可能错用旧参数 | 不能更改解析值 | 保留 |
| generative_ui/lookup_anchor.dart:142 | fromTask·分隔 | 拆分用户整数列表 | 确定性解析 | 项数或数据错误 | 不能更改解析值 | 保留 |
| generative_ui/lookup_anchor.dart:172 | allowsParameters·分隔 | 拆分待核验的用户序列 | 确定性解析 | 旧图核验错误 | 不能更改解析值 | 保留 |
| generative_ui/replay_validation.dart:35 | sequence | 用序列语义区分双元素数组与区间 | 语义判断-会拿走能力或改结果 | 旧图可能被拒绝或跳过核对 | 不能改宿主处理 | 以后 |
| generative_ui/replay_validation.dart:39 | arrays | 提取回答所对应的题面数列 | 确定性解析 | 错核初始数据 | 不能更改解析值 | 保留 |
| generative_ui/replay_validation.dart:44 | original | 拆分题面数值 | 确定性解析 | 样本校验错位 | 不能更改解析值 | 保留 |
| generative_ui/schema.dart:4 | gugaLocalClaim | 拦截图中假冒本机验算的文案 | 权限隐私安全 | 虚假背书漏过或合法图受阻 | 不能越过本机检查 | 保留 |
| history_lookup.dart:187 | _dateWords | 识别相对日期并限定回查范围 | 确定性解析 | 旧图或原话搜索错周 | 不能更改解析值 | 保留 |
| history_lookup.dart:357 | user·空白 | 整理候选用户原话 | 确定性解析 | 目录标签空白错位 | 不能更改解析值 | 保留 |
| history_lookup.dart:360 | user·不可见字符 | 排除不安全的候选行 | 权限隐私安全 | 异常预览混入或漏候选 | 不能越过本机检查 | 保留 |
| history_window.dart:136 | _terms | 抽取选窗和历史回查的词项 | 确定性解析 | 漏掉关键轮次或命中噪声 | 不能更改解析值 | 保留 |
| history_window.dart:170 | _contains·左界 | 核对连字符左侧编号边界 | 确定性解析 | 编号前缀误命中 | 不能更改解析值 | 保留 |
| history_window.dart:171 | _contains·右界 | 核对连字符右侧编号边界 | 确定性解析 | 编号后缀误命中 | 不能更改解析值 | 保留 |
| history_window.dart:324 | letters | 按字母占比补充异文字体系历史 | 确定性解析 | 相关外文轮次落窗偏差 | 不能更改解析值 | 保留 |
| lesson_topic.dart:13 | _phrase | 约束对比提示题名 | 语义判断-只加提示 | 无提示或夹入长句 | 可按原话作答 | 保留 |
| lesson_topic.dart:16 | _han | 计算对比题名中文长度 | 语义判断-只加提示 | 长题不作对比 | 可按原话作答 | 保留 |
| lesson_topic.dart:20 | _key | 归一化主题比较空白 | 确定性解析 | 重复题名被当成相邻题 | 不能更改解析值 | 保留 |
| lesson_topic.dart:21 | _sensitive | 排除私人、指令或敏感题名 | 权限隐私安全 | 提示泄漏或被误拦 | 不能越过本机检查 | 保留 |
| lesson_topic.dart:38 | _name·分隔符 | 合并空格和连字符检查敏感题名 | 权限隐私安全 | 拆字可能绕过过滤 | 不能越过本机检查 | 保留 |
| mcp/mcp.dart:19 | declinesMcp | 识别禁止接入外部工具 | 权限隐私安全 | 请求违背禁用或工具被误关 | 不能越过本机检查 | 保留 |
| memory/chat_evidence.dart:24 | _history | 触发跨会话检索并去除回指词 | 语义判断-会拿走能力或改结果 | 没有触发词就没有旧对话片段 | 仅可申请已开放资料 | 交 AG-3a |
| memory/chat_evidence.dart:29 | _private | 排除含隐私标志的旧会话 | 权限隐私安全 | 整条会话漏拦或被误排 | 不能越过本机检查 | 保留 |
| memory/chat_evidence.dart:38 | needed·拒绝历史 | 拒绝历史时不自动检索 | 权限隐私安全 | 违背拒绝或错过召回 | 不能越过本机检查 | 保留 |
| memory/chat_evidence.dart:142 | retrieve·分句 | 切分可引用的旧用户原话 | 确定性解析 | 片段不完整或混入邻句 | 不能更改解析值 | 保留 |
| memory/memory_evidence.dart:14 | _layout | 归一化原话与事实的标点空白 | 确定性解析 | 证据定位错误 | 不能更改解析值 | 保留 |
| memory/memory_evidence.dart:15 | _word | 避免截取半个技术词 | 确定性解析 | 误认子串为原话 | 不能更改解析值 | 保留 |
| memory/memory_evidence.dart:16 | _particle | 允许省略语气词对齐 | 确定性解析 | 证据错位或漏证 | 不能更改解析值 | 保留 |
| memory/memory_evidence.dart:33 | _sentenceEnd | 定位证据句起点 | 确定性解析 | 约束跨句 | 不能更改解析值 | 保留 |
| memory/memory_evidence.dart:34 | _comma | 划分本人和前句陈述 | 确定性解析 | 归属错位 | 不能更改解析值 | 保留 |
| memory/memory_evidence.dart:35 | _selfClause | 判断后半句是否换回本人 | 权限隐私安全 | 把他人事实记给用户 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:36 | _request | 将完整请求与后续自述分离 | 权限隐私安全 | 临时要求污染本人偏好 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:37 | _lead | 携带假设或转述的前提 | 权限隐私安全 | 截句后把假设当事实 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:121 | _numberEnd | 检查截断点前的数字 | 确定性解析 | 数值被截断 | 不能更改解析值 | 保留 |
| memory/memory_evidence.dart:122 | _decimalPart | 检查截断点后的小数 | 确定性解析 | 数量证据不完整 | 不能更改解析值 | 保留 |
| memory/memory_evidence.dart:123 | _clauseEnd | 限制证据止点 | 确定性解析 | 条件或问号漏掉 | 不能更改解析值 | 保留 |
| memory/memory_evidence.dart:124 | _limited | 补回限定范围 | 权限隐私安全 | 局部偏好被扩大 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:128 | _conditionEnd | 保留前置时间条件 | 权限隐私安全 | 条件性偏好变成通用偏好 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:132 | _contrast | 遇转折否认回看全文 | 权限隐私安全 | 忽略后续否认 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:133 | _quoted | 引文内命中时检查全文 | 权限隐私安全 | 转述被截成本人原话 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:135 | _citation | 拦截引用或他人说法 | 权限隐私安全 | 引文误入个人记忆 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:140 | _scenario | 拦截假设和虚构情景 | 权限隐私安全 | 非现实信息持久化 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:145 | _rolePlay | 整段演绎不作为个人证据 | 权限隐私安全 | 虚构身份污染资料 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:149 | _other | 排除他人事实 | 权限隐私安全 | 张冠李戴 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:155 | _deniedFact | 排除明确否认的事实 | 权限隐私安全 | 否定内容被当成肯定 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:166 | _oneOff | 排除本次、今天等临时要求 | 权限隐私安全 | 临时要求长期化 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:173 | _first | 限制单次先后顺序指令 | 权限隐私安全 | 临时步骤被记住 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:174 | _regular | 识别有长期依据的顺序偏好 | 权限隐私安全 | 长期偏好漏记或误存 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:175 | _past | 非更正场景排除过去事实 | 权限隐私安全 | 过时内容变成当前事实 | 不能越过本机检查 | 保留 |
| memory/memory_evidence.dart:179 | _lostPolarity | 拦截丢失否定前缀的摘录 | 权限隐私安全 | 偏好极性反转 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:12 | 本人凭据 | 拦截自述密码与令牌 | 权限隐私安全 | 口令入库或正常文本被拒 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:16 | 凭据字段 | 拦截验证码和凭据赋值 | 权限隐私安全 | 凭据泄漏或技术说明误拒 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:21 | 密钥前缀 | 拦截具有已知前缀的密钥 | 权限隐私安全 | 密钥漏拦或误拦 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:22 | 服务密钥 | 拦截特定服务密钥格式 | 权限隐私安全 | 密钥漏拦或误拦 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:23 | Bearer | 拦截认证串 | 权限隐私安全 | 身份凭据漏拦 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:24 | 秘密字段 | 识别私钥和访问令牌 | 权限隐私安全 | 敏感字段入库 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:29 | 学号 | 拦截学生编号 | 权限隐私安全 | 标识泄漏或课程号误拒 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:34 | 身份证结构 | 识别无标签身份证号 | 权限隐私安全 | 证件号泄漏或长号误拒 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:37 | 身份证标签 | 拦截带标签证件号 | 权限隐私安全 | 身份信息漏拦 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:39 | 手机号 | 识别独立号码 | 权限隐私安全 | 手机号泄漏或数字误拒 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:40 | 电话标签 | 拦截带标签电话 | 权限隐私安全 | 联系信息漏拦 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:42 | 住址标签 | 拦截家庭与宿舍地址 | 权限隐私安全 | 地址信息漏拦 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:43 | 地址结构 | 拦截连续地名门牌组合 | 权限隐私安全 | 具体位置泄漏或地名误拒 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:49 | _unsupportedSource | 排除猜测、转述等自动候选 | 权限隐私安全 | 无本人依据的内容被保存 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:52 | _autoNoisePatterns | 拦截自动记忆中的注入指令 | 权限隐私安全 | 注入内容持久化 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:62 | _liveData | 排除实时课表等动态数据 | 权限隐私安全 | 旧安排污染记忆或真实偏好漏记 | 不能越过本机检查 | 保留 |
| memory/memory_filter.dart:97 | normalizeMemoryText | 统一去重和墓碑比对文本 | 确定性解析 | 重复或误屏蔽更正信息 | 不能更改解析值 | 保留 |
| memory/memory_filter.dart:126 | memoryTokens·词 | 提取英文和数字词 | 确定性解析 | 相似度失真 | 不能更改解析值 | 保留 |
| memory/memory_filter.dart:129 | memoryTokens·汉字 | 提取中文相邻字 | 确定性解析 | 相似度失真 | 不能更改解析值 | 保留 |
| memory/memory_filter.dart:143 | memoryTokenList·英文 | 提取英文词序列 | 确定性解析 | 比较或召回偏差 | 不能更改解析值 | 保留 |
| memory/memory_filter.dart:146 | memoryTokenList·汉字 | 提取汉字相邻词序列 | 确定性解析 | 比较或召回偏差 | 不能更改解析值 | 保留 |
| memory/memory_filter.dart:177 | wake_up | 将起床归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 起床更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:178 | sleep | 将睡眠归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 睡眠更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:179 | nap | 将午休归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 午休更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:180 | early_class | 将早课归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 早课更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:183 | algorithm_language | 将刷题语言归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 刷题语言更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:189 | major | 将专业归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 专业更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:192 | grade | 将年级归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 年级更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:198 | study_period | 将学习时段归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 学习时段更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:199 | grad_goal | 将升学就业归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 升学就业更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:200 | reply_code | 将代码块归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 代码块更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:201 | reply_table | 将表格归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 表格更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:202 | reply_list | 将列表归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 列表更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:205 | reply_length | 将回复篇幅归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 回复篇幅更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:210 | reply_language | 将回复语言归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 回复语言更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:213 | reply_steps | 将步骤归入同一记忆槽 | 语义判断-会拿走能力或改结果 | 步骤更正漏合并或异项被覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:218 | weekday | 用工作日限定可替换范围 | 语义判断-会拿走能力或改结果 | 工作日与其他时段的偏好混合 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:219 | weekend | 用周末限定可替换范围 | 语义判断-会拿走能力或改结果 | 周末与其他时段的偏好混合 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:220 | exam_week | 用考试周限定可替换范围 | 语义判断-会拿走能力或改结果 | 考试周与其他时段的偏好混合 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:221 | vacation | 用假期限定可替换范围 | 语义判断-会拿走能力或改结果 | 假期与其他时段的偏好混合 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:222 | morning | 用上午限定可替换范围 | 语义判断-会拿走能力或改结果 | 上午与其他时段的偏好混合 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:223 | afternoon | 用下午限定可替换范围 | 语义判断-会拿走能力或改结果 | 下午与其他时段的偏好混合 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:224 | evening | 用晚上限定可替换范围 | 语义判断-会拿走能力或改结果 | 晚上与其他时段的偏好混合 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:270 | _hasExplicitCorrectionEvidence | 识别更正措辞并影响记忆替换 | 语义判断-会拿走能力或改结果 | 旧值滞留或被误覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_filter.dart:318 | _shouldReplaceExisting·拆分 | 拆开多条替换目标 | 确定性解析 | 目标遗漏或错合并 | 不能更改解析值 | 保留 |
| memory/memory_filter.dart:372 | neg | 对比否定和变更极性辅助替换 | 语义判断-会拿走能力或改结果 | 相反偏好并存或误覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_protocol.dart:356 | _explicitRequest | 识别用户主动要求记忆 | 权限隐私安全 | 自动与手动路径混淆 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:363 | explicitMemoryIntent·例外 | 排除疑问、拒绝与回问 | 权限隐私安全 | 将询问当成存储授权 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:365 | _negationPattern | 核对候选和证据极性 | 权限隐私安全 | 相反事实被接受 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:368 | _asciiAnchorPattern | 提取技术名与数字锚点 | 确定性解析 | 事实丢失关键标识 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:369 | _summaryFillerPattern | 过滤摘要套词后再比对 | 权限隐私安全 | 无依据概括通过或改写漏证 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:372 | _optOutPattern | 拒绝保存并阻断相关召回 | 权限隐私安全 | 用户拒绝未生效或误拦 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:377 | _ungroundedSentencePattern | 排除举例、转述等无依据句 | 权限隐私安全 | 假设被用作存储依据 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:395 | _cjkSegments | 提取中文事实片段 | 确定性解析 | 漏证或片段误对齐 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:428 | _clockTime | 对齐自然语言时刻与前后关系 | 确定性解析 | 时段被混同或误拒 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:431 | _relativeYear | 按说话时间折算相对年份 | 确定性解析 | 年份错位 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:432 | _examGoal | 规范专业与考研目标的语序 | 语义判断-会拿走能力或改结果 | 误拒同义事实或放过错序 | 不能撤销本机判定 | 以后 |
| memory/memory_protocol.dart:435 | _grade | 年级要求额外证据 | 权限隐私安全 | 错认身份或年级 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:436 | _correction | 更正语句走顺序核验 | 权限隐私安全 | 新旧值颠倒 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:440 | _factForm·空白 | 对齐去空格事实 | 确定性解析 | 空白导致漏证 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:442 | _factForm·主语 | 归一化记住及本人前缀 | 权限隐私安全 | 主体误归或漏证 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:470 | _factForm·时限 | 清理时刻前介词 | 确定性解析 | 时限对齐失败 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:476 | _correctionForm·刷题 | 对齐算法题表述 | 确定性解析 | 有效更正被拒 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:477 | _correctionForm·现在 | 去除更正时态前缀 | 确定性解析 | 同义更正漏证 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:478 | _correctionForm·改用 | 统一替换动作表达 | 确定性解析 | 误拒等价更正 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:480 | _correctionForm·了 | 去除完成语气词 | 确定性解析 | 句尾差异导致漏证 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:483 | _reported | 排除转述的手动改写 | 权限隐私安全 | 他人事实被保存 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:490 | _nonAssertion | 排除非本人断言 | 权限隐私安全 | 假设被存为事实 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:497 | _denial | 检测改写中的否认 | 权限隐私安全 | 否定语义丢失 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:505 | declinesMemoryStorage·忘记 | 识别要求忘记、禁止存储 | 权限隐私安全 | 拒绝失效或误关存储 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:513 | _literal·句末 | 规范原话末尾标点 | 确定性解析 | 字面证据错配 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:514 | _literal·逗号 | 统一分句空白和逗号 | 确定性解析 | 证据错配 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:515 | _literal·冒号 | 统一说明符和空白 | 确定性解析 | 证据错配 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:550 | evidenceQuote·清理 | 去除候选与原话末尾标点 | 确定性解析 | 原话匹配偏差 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:553 | evidenceQuote·英文断句 | 分开相邻英文句 | 确定性解析 | 混用相邻证据 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:555 | evidenceQuote·句子 | 划分允许提供证据的完整句 | 确定性解析 | 跨句误拼事实 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:587 | evidenceQuote·分句 | 约束事实锚点的证据范围 | 确定性解析 | 跨分句拼接错误 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:681 | withinMemoryRequest·会话 | 限制仅本次对话记住的内容 | 权限隐私安全 | 作用域超过要求 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:688 | withinMemoryRequest·工作区 | 限制课表和学期记忆 | 权限隐私安全 | 记忆跨范围 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:695 | withinMemoryRequest·期限 | 将天数与拟保存期限比对 | 权限隐私安全 | 超期保存或误拒 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:713 | explicitMemoryText·开头 | 去除记忆指令分隔符 | 确定性解析 | 候选首部不匹配 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:714 | explicitMemoryText·截句 | 限制主动保存的原话范围 | 权限隐私安全 | 邻句被误存 | 不能越过本机检查 | 保留 |
| memory/memory_protocol.dart:724 | explicitMemoryText·候选 | 统一候选结尾标点 | 确定性解析 | 原话比对失效 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:795 | _quotedExample | 排除示例中的保存承诺 | 确定性解析 | 误加未保存说明 | 不能更改解析值 | 保留 |
| memory/memory_protocol.dart:799 | _remember | 检测回答中的记住承诺 | 语义判断-会拿走能力或改结果 | 未保存说明遗漏或多加 | 不能撤销本机判定 | 以后 |
| memory/memory_protocol.dart:804 | _future | 识别承诺的未来范围 | 语义判断-会拿走能力或改结果 | 将临时回复当长期承诺 | 不能撤销本机判定 | 以后 |
| memory/memory_protocol.dart:809 | _commitment | 核对将来承诺 | 语义判断-会拿走能力或改结果 | 措辞触发多余说明或漏报 | 不能撤销本机判定 | 以后 |
| memory/memory_protocol.dart:815 | _localOnly | 排除仅当前对话的承诺 | 语义判断-会拿走能力或改结果 | 说明误加或漏报 | 不能撤销本机判定 | 以后 |
| memory/memory_protocol.dart:827 | promisesFutureMemory·分句 | 在同一句核对承诺和期限 | 确定性解析 | 跨句错误组合 | 不能更改解析值 | 保留 |
| memory/memory_recall.dart:97 | _generalExplanation | 区分通用讲解与活动偏好 | 语义判断-会拿走能力或改结果 | 常驻范围偏差 | 仅可申请已开放资料 | 交 AG-3a |
| memory/memory_recall.dart:98 | _conditional | 限制条件偏好成为通用常驻项 | 语义判断-会拿走能力或改结果 | 错带或漏带个人上下文 | 仅可申请已开放资料 | 交 AG-3a |
| memory/memory_recall.dart:121 | _activity | 提取活动条件控制偏好注入 | 语义判断-会拿走能力或改结果 | 错过指定活动或无关场景套用 | 仅可申请已开放资料 | 交 AG-3a |
| memory/memory_recall.dart:139 | _latinTopic | 选择词边界比较方式 | 确定性解析 | 学科名误匹配 | 不能更改解析值 | 保留 |
| memory/memory_recall.dart:145 | _inTopic | 精确比较转义后的外文主题 | 确定性解析 | 误带其他学科资料 | 不能更改解析值 | 保留 |
| memory/memory_recall.dart:185 | _concepts·访谈 | 增加访谈相关记忆的召回分 | 语义判断-只加提示 | 访谈背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:186 | _concepts·音频转写 | 增加音频转写相关记忆的召回分 | 语义判断-只加提示 | 音频转写背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:190 | _concepts·晨间 | 增加晨间相关记忆的召回分 | 语义判断-只加提示 | 晨间背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:191 | _concepts·睡眠 | 增加睡眠相关记忆的召回分 | 语义判断-只加提示 | 睡眠背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:192 | _concepts·订正 | 增加订正相关记忆的召回分 | 语义判断-只加提示 | 订正背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:193 | _concepts·口语 | 增加口语相关记忆的召回分 | 语义判断-只加提示 | 口语背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:197 | _concepts·求职 | 增加求职相关记忆的召回分 | 语义判断-只加提示 | 求职背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:201 | _concepts·论文 | 增加论文相关记忆的召回分 | 语义判断-只加提示 | 论文背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:205 | _concepts·演讲 | 增加演讲相关记忆的召回分 | 语义判断-只加提示 | 演讲背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:209 | _concepts·协作 | 增加协作相关记忆的召回分 | 语义判断-只加提示 | 协作背景排序偏差 | 可按原话作答 | 保留 |
| memory/memory_recall.dart:265 | _wordPattern | 召回索引提取词和数字 | 确定性解析 | 无法按关键词召回 | 不能更改解析值 | 保留 |
| memory/memory_recall.dart:266 | _hanPattern | 连续汉字展开短词 | 确定性解析 | 相关度偏差 | 不能更改解析值 | 保留 |
| memory/memory_statement.dart:3 | _yearChange | 提取年级更新后的事实 | 语义判断-会拿走能力或改结果 | 旧年级残留或误覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_statement.dart:8 | _studyChange | 提取改学前后的对象 | 语义判断-会拿走能力或改结果 | 旧学习方向误留或误删 | 不能撤销本机判定 | 以后 |
| memory/memory_statement.dart:15 | _study | 识别本人正在学习的对象 | 语义判断-会拿走能力或改结果 | 新旧学习项错误合并 | 不能撤销本机判定 | 以后 |
| memory/memory_statement.dart:23 | _subjectKey | 去掉语言后缀再比较 | 确定性解析 | 学习对象错配 | 不能更改解析值 | 保留 |
| memory/memory_statement.dart:42 | switchesStudy | 区分改学与同时学习 | 语义判断-会拿走能力或改结果 | 错误替换已有学习项 | 不能撤销本机判定 | 以后 |
| memory/memory_statement.dart:45 | _subjectScope | 提取回答偏好适用的学科 | 语义判断-会拿走能力或改结果 | 条件丢失或误限其他科目 | 不能撤销本机判定 | 以后 |
| memory/memory_statement.dart:59 | _replyStyle | 识别回答习惯用于归类及合并 | 语义判断-会拿走能力或改结果 | 习惯和回答要求互相覆盖 | 不能撤销本机判定 | 以后 |
| memory/memory_statement.dart:67 | _formatOnly | 识别单纯要求回答格式 | 语义判断-会拿走能力或改结果 | 工具使用习惯误当回答习惯 | 不能撤销本机判定 | 以后 |
| memory/memory_statement.dart:75 | isReplyStyle·长期格式 | 识别持续性的格式要求 | 语义判断-会拿走能力或改结果 | 通用偏好漏召或错误归类 | 不能撤销本机判定 | 以后 |
| model_adapter.dart:207 | ModelPlan·代码 | 代码请求增加输出和步骤并排除报告 | 语义判断-会拿走能力或改结果 | 预算或续写策略错误 | 可精简，不能调上限 | 以后 |
| model_adapter.dart:213 | ModelPlan·互动 | 互动请求增加输出和步骤 | 语义判断-会拿走能力或改结果 | 图解截断风险或多预留 | 可精简，不能调上限 | 以后 |
| model_adapter.dart:219 | ModelPlan·多步 | 多步研究预留较多轮次与输出 | 语义判断-会拿走能力或改结果 | 过早停步或多预留 | 可精简，不能调上限 | 以后 |
| notice_review.dart:17 | _year | 提取要求和通知中的年份 | 确定性解析 | 核错年份或漏掉来源 | 不能更改解析值 | 保留 |
| notice_review.dart:18 | _edition | 比对赛事届次 | 确定性解析 | 不同届混用或被拒 | 不能更改解析值 | 保留 |
| notice_review.dart:19 | _region | 提取赛区并限制来源 | 语义判断-会拿走能力或改结果 | 地区范围判错 | 可补证，不能强制交付 | 以后 |
| notice_review.dart:20 | _weak | 排除往届或非权威来源 | 语义判断-会拿走能力或改结果 | 误拒原文或接受弱来源 | 可补证，不能强制交付 | 以后 |
| notice_review.dart:24 | _primary | 判断是否要求或找到主办方材料 | 语义判断-会拿走能力或改结果 | 正文被替换或失去复核 | 可补证，不能强制交付 | 以后 |
| notice_review.dart:28 | _notice | 判断通知类请求和候选 | 语义判断-会拿走能力或改结果 | 通知复核误开或漏开 | 可补证，不能强制交付 | 以后 |
| notice_review.dart:35 | requested·赛事时间 | 触发赛事日期专项复核 | 语义判断-会拿走能力或改结果 | 可能强制替换模型回答 | 可补证，不能强制交付 | 以后 |
| notice_review.dart:44 | _subjects·引号 | 从引号中提取活动名 | 确定性解析 | 活动范围不符 | 不能更改解析值 | 保留 |
| notice_review.dart:57 | _subjects·背景 | 剔除背景词定位赛事名 | 语义判断-会拿走能力或改结果 | 主题截错而拒绝来源 | 可补证，不能强制交付 | 以后 |
| notice_review.dart:60 | _subjects·前缀 | 剔除检索指令前缀 | 语义判断-会拿走能力或改结果 | 前缀混入主题 | 可补证，不能强制交付 | 以后 |
| notice_review.dart:61 | _subjects·后缀 | 按赛事后缀提取对象 | 语义判断-会拿走能力或改结果 | 真实活动未识别或错判不同赛事 | 可补证，不能强制交付 | 以后 |
| notice_review.dart:121 | inspectPage·截止 | 检测截止日期证据以识别冲突 | 语义判断-会拿走能力或改结果 | 截止信息漏核或触发冲突 | 可补证，不能强制交付 | 以后 |
| notice_review.dart:128 | inspectPage·数字 | 统一日期数字比较 | 确定性解析 | 不同格式被当冲突 | 不能更改解析值 | 保留 |
| reply_intent.dart:4 | requestsTextDrawing | 请求字符图时限制原生图卡 | 语义判断-会拿走能力或改结果 | 正确图卡可能被隐藏 | 不能改宿主处理 | 以后 |
| reply_intent.dart:9 | requestsTextDrawing·否定 | 取消字符图限制 | 语义判断-会拿走能力或改结果 | 原生图卡误开或误关 | 不能改宿主处理 | 以后 |
| reply_intent.dart:16 | requestsSvgSource·SVG | 识别SVG源码对象 | 语义判断-会拿走能力或改结果 | 代码被当作图或反之 | 不能改宿主处理 | 以后 |
| reply_intent.dart:17 | requestsSvgSource·源码 | 识别源码交付要求 | 语义判断-会拿走能力或改结果 | 源码保护或图卡抑制失效 | 不能改宿主处理 | 以后 |
| reply_intent.dart:21 | requestsSvgSource·否定 | 识别拒绝源码 | 语义判断-会拿走能力或改结果 | 错把图示当源码 | 不能改宿主处理 | 以后 |
| reply_intent.dart:28 | keepSvgCode | 仅代码时保留SVG代码块 | 语义判断-会拿走能力或改结果 | 交付形式错误 | 不能改宿主处理 | 以后 |
| reply_intent.dart:36 | declined | 纯文字或拒绝图卡时限制输出 | 语义判断-会拿走能力或改结果 | 有效图卡被剔除或不合要求 | 不能改宿主处理 | 以后 |
| report.dart:14 | _intent | 触发报告提示、长输出和续写 | 语义判断-会拿走能力或改结果 | 首稿预留和补写错误 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:23 | _limit | 识别否定、短答和篇幅上限 | 语义判断-会拿走能力或改结果 | 错关或错开报告流程 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:31 | _other | 排除问义、小比较与非写作请求 | 语义判断-会拿走能力或改结果 | 答案进入错误的补写流程 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:53 | _emptyHeading | 末行标题触发接续 | 语义判断-会拿走能力或改结果 | 正常收尾被补或遗漏空节 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:57 | _unfinished | 识别末尾残句 | 语义判断-会拿走能力或改结果 | 错接半句或遗漏断点 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:62 | _promise | 把预告转为未交付检查 | 语义判断-会拿走能力或改结果 | 将正文当预告或漏掉承诺 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:69 | _request | 抽取必须交付的栏目 | 语义判断-会拿走能力或改结果 | 误补或漏补栏目 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:79 | _optional | 排除可选及否定项 | 语义判断-会拿走能力或改结果 | 省略必需项或强补拒绝项 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:84 | _schedule | 检查是否已交时间表 | 语义判断-会拿走能力或改结果 | 误判交付状态 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:88 | _timed | 用日期与里程碑判断时间表零散证据 | 语义判断-会拿走能力或改结果 | 有日期即误当完成或重复补写 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:94 | _list | 用列表标记判断清单与收尾 | 语义判断-会拿走能力或改结果 | 清单误补或残句漏补 | 可在首稿写全，不能控制续写 | 以后 |
| report.dart:119 | _required·断句 | 分开必需与可选要求 | 确定性解析 | 否定范围错位 | 不能更改解析值 | 保留 |
| report.dart:162 | supplement·句末 | 识别截断处是否自然收尾 | 确定性解析 | 拼接位置错误 | 不能更改解析值 | 保留 |
| research.dart:22 | publicKeywords | 排除敏感或非公开检索词 | 权限隐私安全 | 错误外发或查询被拒 | 不能越过本机检查 | 保留 |
| research.dart:44 | SearchPrivacy._other | 去除分隔符再比对受保护内容 | 权限隐私安全 | 拆写泄漏或误拦 | 不能越过本机检查 | 保留 |
| research.dart:190 | SearchPrivacy._units | 按汉字、外文词和数字串计算照抄长度 | 权限隐私安全 | 整句漏拦或公开名称被拦 | 不能越过本机检查 | 保留 |
| research.dart:221 | SearchPrivacy._spaced | 找出被空格或短横隔开的长号码 | 权限隐私安全 | 号码漏拦或公开词被拦 | 不能越过本机检查 | 保留 |
| research.dart:222 | SearchPrivacy._years | 放行整串都是年份的学年写法 | 权限隐私安全 | 学年查询被拒 | 不能越过本机检查 | 保留 |
| research.dart:295 | 个人标记 | 补查个人信息提示词 | 权限隐私安全 | 漏保护或公开词被拦 | 不能越过本机检查 | 保留 |
| skills.dart:118 | command | 斜杠命令取首词 | 确定性解析 | 专用范围不能按命令生效 | 不能更改解析值 | 保留 |
| skills.dart:139 | fromMessage | 截去序列化附件行再判技能 | 确定性解析 | 附件正文影响标签 | 不能更改解析值 | 保留 |
| skills.dart:154 | _stats | 识别统计标签及限制分句里的统计 | 权限隐私安全 | 统计可读范围错误 | 不能越过本机检查 | 保留 |
| skills.dart:155 | _exams | 识别考试标签及限制分句里的考试 | 权限隐私安全 | 考试及依赖工具范围错误 | 不能越过本机检查 | 保留 |
| skills.dart:156 | _availability | 识别空档、附加指引并约束查询 | 权限隐私安全 | 空档权限或指引错误 | 不能越过本机检查 | 保留 |
| skills.dart:157 | _agenda | 识别日程标签及限制分句里的课表 | 权限隐私安全 | 日程及派生查询范围错误 | 不能越过本机检查 | 保留 |
| skills.dart:163 | namedQueries·exams | 识别英文考试读范围 | 权限隐私安全 | 漏掉拒绝或授权 | 不能越过本机检查 | 保留 |
| skills.dart:166 | namedQueries·availability | 识别英文空档读范围 | 权限隐私安全 | 空档工具错开或错关 | 不能越过本机检查 | 保留 |
| skills.dart:172 | namedQueries·课程 | 识别课程和英文日程读范围 | 权限隐私安全 | 课程工具错开或错关 | 不能越过本机检查 | 保留 |
| skills.dart:179 | _study | 标记复习并附规划指引、调整步数 | 语义判断-会拿走能力或改结果 | 规划提示和可用轮数不符 | 不能改宿主处理 | 以后 |
| skills.dart:196 | _match·调课 | 匹配调课标签并影响直接搜索及紧邻承接 | 语义判断-会拿走能力或改结果 | 错过原图或误走直接搜索 | 不能改宿主处理 | 以后 |
| skills.dart:199 | _match·识别 | 匹配扫描动作并影响直接搜索及承接 | 语义判断-会拿走能力或改结果 | 识别标签和后续分流错误 | 不能改宿主处理 | 以后 |
| skills.dart:200 | _match·对象 | 匹配扫描素材并影响直接搜索及承接 | 语义判断-会拿走能力或改结果 | 素材判断干扰分流 | 不能改宿主处理 | 以后 |
| skills.dart:204 | _match·考试变更 | 优先选择考试标签 | 语义判断-只加提示 | 组合任务标签及指引错位 | 可按原话作答 | 保留 |
| skills.dart:209 | _match·排除日程 | 变更和统计不优先归日程 | 语义判断-会拿走能力或改结果 | 标签及直接搜索路径错位 | 不能改宿主处理 | 以后 |
| source_evidence.dart:18 | _date | 从引用证据提取日历值 | 确定性解析 | 日期缺失或错列 | 不能更改解析值 | 保留 |
| source_evidence.dart:39 | record·代码 | 剔除示例后匹配来源引文 | 确定性解析 | 代码中的示例被算入证据 | 不能更改解析值 | 保留 |
| source_evidence.dart:43 | record·分句 | 以句为单位记录带来源的主张 | 确定性解析 | 引用上下文错位 | 不能更改解析值 | 保留 |
| turn_decision.dart:15 | _lead | 去除场景指令前导语 | 权限隐私安全 | 角色边界误判 | 不能越过本机检查 | 保留 |
| turn_decision.dart:20 | _start | 重开角色扮演并重置起点 | 权限隐私安全 | 旧剧情混入或消失 | 不能越过本机检查 | 保留 |
| turn_decision.dart:25 | _enter | 进入或接续剧情，隔离工具与记忆 | 权限隐私安全 | 现实请求被限制或虚构内容进入现实 | 不能越过本机检查 | 保留 |
| turn_decision.dart:30 | _exit | 退出剧情并截断剧情上下文 | 权限隐私安全 | 退出失败或误开现实工具 | 不能越过本机检查 | 保留 |
| turn_decision.dart:166 | _noTools | 识别全面禁用工具 | 权限隐私安全 | 拒绝失效或整轮工具关闭 | 不能越过本机检查 | 保留 |
| turn_decision.dart:176 | _scheduleRequest | 区分明确日程需求与先询问资料授权 | 权限隐私安全 | 多询问或误判范围 | 不能越过本机检查 | 保留 |
| turn_decision.dart:180 | _noPersonal | 识别个人资料否定词 | 权限隐私安全 | 读工具及记忆范围错误 | 不能越过本机检查 | 保留，M0 起由 `_refusals` 统一断句 |
| turn_decision.dart:188 | _declined·断句 | 限定否定记忆的分句 | 权限隐私安全 | 否定跨句或失效 | 不能越过本机检查 | 保留 |
| turn_decision.dart:199 | _restrictedQueries·断句 | 分离允许与拒绝的查询对象 | 权限隐私安全 | 组合读取范围错置 | 不能越过本机检查 | 保留 |
| turn_decision.dart:207 | _restrictedQueries·个人资料 | 整体拒绝个人信息读取 | 权限隐私安全 | 错留或错关查询 | 不能越过本机检查 | 保留 |
| turn_decision.dart | _fileTarget | 将拒绝关联到资料库文件 | 权限隐私安全 | 查找未遵守拒绝或被误关 | 不能越过本机检查 | 资料库新增，不计入基线总数，与 `_memoryTarget`、`_chatTarget` 共用同一套拒绝判断。`_writes` 的「修改」放宽为「改」，「不要改动…」不再当作拒绝读取 |
| turn_decision.dart:218 | _personalMemory | 将拒绝关联到记忆与偏好 | 权限隐私安全 | 召回未遵守拒绝或被误关 | 不能越过本机检查 | M0 改为 `_memoryTarget`、`_chatTarget`，拒绝读取与拒绝保存分开 |
| turn_decision.dart:226 | _add | 附件新增提案范围 | 权限隐私安全 | 该轮漏开或误开新增提案 | 不能越过本机检查 | 保留 |
| turn_decision.dart:230 | _adjust | 附件调课提案范围 | 权限隐私安全 | 该轮漏开或误开调课提案 | 不能越过本机检查 | 保留 |
| turn_decision.dart:237 | _query | 附件中的显式课表查询 | 权限隐私安全 | 错过或扩大读取 | 不能越过本机检查 | 保留 |
| turn_decision.dart:250 | _attachmentScope·统计 | 单独开放附件统计 | 权限隐私安全 | 统计不可用或错开 | 不能越过本机检查 | 保留 |
| turn_decision.dart:291 | resolve·askFirst | 模糊个人背景先请求授权 | 权限隐私安全 | 错过授权或额外询问 | 不能越过本机检查 | 保留 |
| turn_history.dart:373 | _selection | 将上一轮空档卡替换成当前选择摘要 | 语义判断-会拿走能力或改结果 | 缺少用户选中日期与时段 | 仅可申请已开放资料 | 交 AG-3a |
| turn_input.dart:258 | directSearch | 排除含复合指令或标点的直接搜索 | 语义判断-会拿走能力或改结果 | 普通对话被绕过或单次查询未直达 | 不能改宿主处理 | 以后 |
| turn_shape.dart:4 | _reference | 判断指代、追问并参与新题排除 | 语义判断-会拿走能力或改结果 | 丢掉追问上下文或串入上题 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:15 | _prefix | 剥离讲解请求并排除说明性编辑分句 | 语义判断-会拿走能力或改结果 | 把讲解当编辑或误切历史 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:22 | _otherGoal | 排除寒暄、个人任务等题名候选 | 语义判断-会拿走能力或改结果 | 普通请求被当作独立题目 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:32 | _nominal | 限定独立题名字形和长度 | 语义判断-会拿走能力或改结果 | 长题与短追问可能分错 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:38 | _questionOrContinuation | 排除疑问或续接开头 | 语义判断-会拿走能力或改结果 | 问句被截成新题 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:47 | subject | 去掉末尾标点 | 语义判断-会拿走能力或改结果 | 影响题名和回指比较 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:49 | _sentenceEnd | 切分首句和后续要求 | 语义判断-会拿走能力或改结果 | 后句代词可能误指上轮 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:50 | _priorTurn | 检出上一轮或刚操作的读数 | 语义判断-会拿走能力或改结果 | 不带读数或错误承接 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:64 | refersBack·短问句 | 将无主语追问连到上轮 | 语义判断-会拿走能力或改结果 | 残句丢失上下文 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:79 | refersBack·后句 | 识别首句新主题后的补充要求 | 语义判断-会拿走能力或改结果 | 本题指代与上轮混淆 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:87 | refersBack·省略句 | 数值与简短修改延续上题 | 语义判断-会拿走能力或改结果 | 数值续问丢失限定 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:105 | _anchor | 提取英文和编号作同题锚点 | 语义判断-会拿走能力或改结果 | 漏掉重复主题或串题 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:106 | _generic | 排除通用英文锚点 | 语义判断-会拿走能力或改结果 | 通用词造成误承接 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:109 | _outputRequest | 去掉重复主题末尾的输出指令 | 语义判断-会拿走能力或改结果 | 后缀干扰题名匹配 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:122 | repeatsSubject·编号 | 放行纯数字编号 | 语义判断-会拿走能力或改结果 | 编号关联失败 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:128 | repeatsSubject·汉字 | 提取连续四字匹配近轮 | 语义判断-会拿走能力或改结果 | 同词片段造成误承接 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:133 | repeatsSubject·数字 | 调整含数字锚点最短长度 | 语义判断-会拿走能力或改结果 | 短代号被忽略或误认 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:160 | startsTopic·疑问成分 | 疑问句不当独立题名 | 语义判断-会拿走能力或改结果 | 提问可能切断历史 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:169 | startsTopic·空泛宾语 | 排除只要求举例、细节等的短语 | 语义判断-会拿走能力或改结果 | 追问可能丢上题 | 只能在允许时申请回查 | AG-2b 已改 |
| turn_shape.dart:172 | _switch | 明示换题触发startsTopic并经lessonStart截历史、停取图 | 语义判断-会拿走能力或改结果 | 上文丢失或跨题混入 | 不能恢复已截历史 | 保留（明确换题） |
| turn_shape.dart:184 | independentSubject | 限定可作相邻讲解提示的主题 | 语义判断-只加提示 | 无对比提示或提示不相关 | 可按原话作答 | 保留 |
| turn_shape.dart:190 | concise | 简答限制影响相邻提示和报告预留 | 语义判断-会拿走能力或改结果 | 多发报告提示或少给续写机会 | 不能改宿主处理 | 以后 |
| turn_shape.dart:202 | _removal | 通过allowsRemoval决定结构缺失能否交付 | 语义判断-会拿走能力或改结果 | 有意删除被修回或误放行 | 不能阻止结构修复 | 只用来识别否定句，不再决定能否交付；控件减少由模型核对原话 |
| turn_shape.dart:203 | _action | 判断编辑和省略对象是否为动作 | 语义判断-会拿走能力或改结果 | 原件或删除判断依赖动词 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:212 | _uncertain | 疑问及假设排除编辑 | 语义判断-会拿走能力或改结果 | 问句式编辑拿不到原件或被修回 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:219 | _enumerate | 忽略列举说明中的动作 | 语义判断-会拿走能力或改结果 | 描述被当操作或真实修改被忽略 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:224 | _negative | 只认肯定分句中的编辑 | 语义判断-会拿走能力或改结果 | 否定范围影响原件和删除许可 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:230 | _code | 屏蔽行内代码中的动作字样 | 确定性解析 | 示例误触发编辑 | 不能更改解析值 | 保留 |
| turn_shape.dart:231 | _clauses | 切开否定和肯定分句 | 确定性解析 | 改动指令相互遮蔽 | 不能更改解析值 | 保留 |
| turn_shape.dart:232 | _remainder | 保留其余项时允许其他动作 | 语义判断-会拿走能力或改结果 | 否定扩散到整个请求 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:236 | _omit | 识别省去某物的说法 | 语义判断-会拿走能力或改结果 | 省略意图被当拒绝并修回 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:240 | _deniedAction | 排除被否定的操作 | 语义判断-会拿走能力或改结果 | 误把禁止编辑当作移除 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:257 | number | 解析中英文图号并与标题交集定位 | 确定性解析 | 图号错配或无法唯一定位 | 不能更改解析值 | 保留 |
| turn_shape.dart:264 | adjacent | 识别邻图指代并限定最近单图 | 语义判断-会拿走能力或改结果 | 多图或非标准指代落空 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:270 | quote | 按引用行原文定位并剔除引用里的动作 | 确定性解析 | 误把引文当指令或定位失败 | 不能更改解析值 | 保留 |
| turn_shape.dart:271 | _literal | 提取引号范围并排除标题中的动作 | 确定性解析 | 引号中的动作影响编辑判断 | 不能更改解析值 | 保留 |
| turn_shape.dart:299 | _intent·否定改 | 排除直接禁止修改的分句 | 语义判断-会拿走能力或改结果 | 改图资格被整句否决 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:323 | _otherTarget | 排除其他时间或业务对象的紧邻编辑 | 语义判断-会拿走能力或改结果 | 取错邻图或遗漏承接 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:328 | _report | 排除第一人称叙述式修改 | 语义判断-会拿走能力或改结果 | 英文意向或中文自述误分 | 仅可尝试授权回查 | 本单改 |
| turn_shape.dart:348 | _leadingEdit | 无图字时也允许显式定位旧图 | 语义判断-会拿走能力或改结果 | 非典型开头定位失败 | 仅可尝试授权回查 | 本单改 |
| user_skills.dart:58 | 斜杠点名 | 解析显式用户技能名 | 确定性解析 | 错失点名技能 | 不能更改解析值 | 保留 |
| web_search.dart:20 | declinesWeb | 识别禁止联网 | 权限隐私安全 | 错发搜索或错关联网 | 不能越过本机检查 | 保留 |
| web_search.dart:26 | explicitlyRequestsWeb | 触发显式搜索路径和模式 | 语义判断-会拿走能力或改结果 | 误绕过普通回答或没走直接搜索 | 不能改宿主处理 | 以后 |
| web_search.dart:59 | _privatePart | 阻止敏感链接参数 | 权限隐私安全 | 隐私链接漏出或来源失效 | 不能越过本机检查 | 保留 |
| web_search.dart:68 | 链接安全 | 排除用户信息及异常字符链接 | 权限隐私安全 | 不安全来源漏过或拒绝 | 不能越过本机检查 | 保留 |
| web_search.dart:89 | 本地域名 | 拦截本地与内部域后缀 | 权限隐私安全 | 内部地址露出或公开来源被拒 | 不能越过本机检查 | 保留 |
| web_search.dart:128 | referencesMatch·链接 | 提取回答中的链接核对来源 | 确定性解析 | 合法正文被拒或错误引用漏过 | 不能更改解析值 | 保留 |
| web_search.dart:131 | referencesMatch·裸网址 | 核对正文网址 | 确定性解析 | 未知来源漏过或引用被拒 | 不能更改解析值 | 保留 |
| web_search.dart:136 | referencesMatch·尾标点 | 修剪网址句末标点 | 确定性解析 | 误判来源 | 不能更改解析值 | 保留 |
| web_search.dart:151 | _citations | 识别正文引文并避开代码 | 确定性解析 | 数字被误当引用或漏读 | 不能更改解析值 | 保留 |
| web_search.dart:164 | citationNumbers | 展开编号范围 | 确定性解析 | 错误归因或末段被撤 | 不能更改解析值 | 保留 |
| web_search.dart:586 | 搜索协议 | 拒绝搜索回复夹带操作协议 | 权限隐私安全 | 不可信内容混入或搜索被拒 | 不能越过本机检查 | 保留 |
