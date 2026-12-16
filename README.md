<div align="center">

<img src="docs/icon/guga-icon-1024.png" width="112" alt="咕嘎课程表图标">

# 咕嘎课程表

**不用注册、不连服务器的课程表。打开就是今天的课，课表只存在你自己的手机上。**

[![Release](https://img.shields.io/github/v/release/zhouwu97/guga-class?label=%E4%B8%8B%E8%BD%BD&color=4c8bf5)](https://github.com/zhouwu97/guga-class/releases)
![平台](https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-Android%20%7C%20iOS-6aa84f)
![Flutter](https://img.shields.io/badge/Flutter-3.41-02569B?logo=flutter)
[![License](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)

[下载](#下载) · [功能](#功能) · [支持的学校](#支持的学校) · [隐私](#隐私) · [常见问题](#常见问题) · [开发](#开发与构建)

</div>

---

## 为什么是咕嘎

因为咕咕嘎嘎！

- **打开先看今天**：正在上哪节、还剩几分钟、下一节在哪个教室，一屏看完。
- **一键导入教务**：内置 329 个学校入口，覆盖正方、强智、青果、乘方等常见教务系统；不在列表里的学校也能填教务网址导入。
- **调课不怕乱**：停课、调课、换教室都记成调整，教务原始排课不动，随时能恢复。
- **本地存储**：无需注册，课表和可选的教务登录凭据保存在本机，凭据加密存储。
- **好看**：液态玻璃底栏、跟随壁纸取色、自定义背景图和课程块颜色，深浅色随手切。

<p align="center">
  <img src="docs/screenshots/today.png" width="24%" alt="今天：当日小结与课程时间轴">
  <img src="docs/screenshots/week.png" width="24%" alt="课表：周视图">
  <img src="docs/screenshots/course-detail.png" width="24%" alt="课程详情与调整">
  <img src="docs/screenshots/import.png" width="24%" alt="导入：329 所学校">
</p>
<p align="center">
  <img src="docs/screenshots/import-preview.png" width="24%" alt="导入预览：核对课程与作息">
  <img src="docs/screenshots/today-dark.png" width="24%" alt="深色模式：今天">
  <img src="docs/screenshots/week-dark.png" width="24%" alt="深色模式：课表">
</p>

<p align="center"><sub>截图为 Android 模拟器上的演示课表</sub></p>

## 下载

在 [GitHub Releases](https://github.com/zhouwu97/guga-class/releases) 下载最新版本；尚未发布对应版本时，可按[开发与构建](#开发与构建)自行打包。

| 平台 | 安装包 | 说明 |
| --- | --- | --- |
| Android 7.0+ | `*-full-arm64.apk` 或 `*-store-arm64.apk` | 绝大多数手机选这个 |
| Android（通用） | `*-full-universal.apk` 或 `*-store-universal.apk` | 老旧或特殊架构设备使用 |
| iOS | `*-full-ios-unsigned.ipa` 或 `*-store-ios-unsigned.ipa` | 需自行签名安装，真机尚未完整实测 |

咕嘎有两个发行版，共用同一份代码和应用标识，AI 与更新方式如下：

| 发行版 | 咕嘎 AI | 更新 |
| --- | --- | --- |
| **GitHub 完整版** | 自填兼容 Chat Completions 的接口和 API Key 后，可直接对话、识图和查询课表 | 「关于」里可检查 GitHub 新版 |
| **应用商店版** | 复制提示词，连同截图发给任意 AI，再把回复粘贴回来；App 自身不调用任何模型，包里也不含调用代码 | 交给应用商店 |

## 功能

### 今天

- 标题下标明第几教学周和日期，日期条列出本周七天，圆点数就是当天课数。
- 主卡显示正在上的课（剩余分钟和进度）或下一节（倒计时）；课上完后变成当日小结，没课时给出两周内的下一节。
- 时间轴在当前时刻画一条红线，标出半小时以上的空档；下方是接下来六天的课程卡片。
- 左右滑动切换日期，可跨周末、跨学期相邻周；不在今天时点「回到今天」或底栏「今天」即可返回。
- 离开「今天」页时，底栏上方多一条「下一节」，点一下回来。

### 课表

- 周视图展示整周课程，点星期栏跳到那一天，右上角切换学期课表。
- 手动添加或 AI 导入的考试按日期和时间显示在周课表。与课程、其他考试重叠或落在课间的考试列在表头，点考试可看详情。确认导入后点「在课表查看」可跳到对应周。
- 多张课表并存：在「设置 → 课表与存档」新建、复制、删除课表，左滑删除后有 5 秒撤销。
- 教务课程可整门改名，教师、教室可按全部周次、当周或指定周次修改；刷新教务时保留本机修改，并提示与教务冲突的字段，随时可恢复教务原值。
- 手动添加课程、临时补课（只占那一周）、停课、调课，删掉的课在「已删除的课程」里找回。
- 「教学周与作息」支持基础作息和按日期生效的分季作息（如夏季、冬季作息），可从其他课表复制，增删节次会同步到各套方案。

### 导入

- 空课表可直接点「今天」页的「去导入」。常用导入功能时，在「设置 → 外观 → 底栏入口」把默认的「AI」切换为「导入」。切换后仍能从同一组设置里的「咕嘎 AI」打开对话。
- **学校教务**：搜学校名、简称、教务类型或适配器编号，在 App 内登录教务后导入。
- **教务网址**：列表里没有的学校，填正方、强智、青果、乘方教务的 HTTPS 登录页即可，保存为「自定义」学校。
- **文件**：完整备份、课程明细 JSON、CSV、HTML 表格、ICS 日历和 WakeUp 课程表导出文件。
- 点底栏的「AI」可打开**咕嘎 AI**，也可以在今天或课表页点「＋ → 咕嘎 AI」直接展开输入框。上传截图、粘贴通知或导入文本，核对后逐项应用课程和考试变动。删除整门课仅支持手动课程。最近一次应用可在当前会话撤销，课表发生其他变化后失效。
  - [4.0 开发版运行与验证说明](docs/ai-4-runtime.md)涵盖任务预算、安全恢复、文件工具、远程 MCP、记忆、图解和联网授权。
  - 完整版从「设置 → 咕嘎 AI」或对话侧栏的齿轮进入 AI 设置。点输入框的「＋」可选择相机、照片或文件，每条消息最多添加 10 个附件。点模型名可在小窗中调整思考强度（轻度、中、高、极高、Ultra），再点小窗中的模型名可切换模型。实际支持的档位取决于接口和模型。
  - 思考强度默认「轻度」（`low`），点外面即可收起，输入内容会保留。旧的「自动」和关闭档迁移到轻度，其他有效选择保留。进入「管理接口与 API Key」点「测试连接」可查看流式首字时间或整段响应时间。测试会向接口发送一句简短问题并消耗用量，最多等待 5 秒。测试期间仍可修改设置或切换接口。
  - 完整版默认使用完整的 v2 互动图解，无需选择档位。点新对话页的「体验互动图解」，可以离线调节楼梯级数、逐步演示二分查找，或拖动滑块观察抛物线上的点。体验时不会发送消息或保存对话。
  - 对话中，模型会根据问题选择是否配图。试试「用二分查找在 2、6、9、13、21、35 中找 13，逐步演示」。图解会随回答逐步显示。调节控件时只在本机计算，接着追问这张图时，会随请求附上滑块和步进器的当前数值。复制回答时，图解会显示为「[互动图解]」。
  - 完整版可在「设置 → 咕嘎 AI → 管理接口与 API Key」中编辑接口，展开「高级设置」选择「联网搜索」。默认「自动判断」，也可选「强制联网」或「禁止联网」。默认使用当前 HTTPS 接口的 Responses 搜索，也可选 Tavily 并填写独立密钥。搜索和多轮模型调用可能额外计费。
  - 查询公开资料时，默认逐次确认检索词，可编辑或取消。可授权本轮补查或在高级设置中持续允许指定服务检索，改回「每次确认」并保存即可撤销。直接读取来源网页会单独确认。检索结果会交给当前模型，来源可点开核对。输入框「＋ → 联网搜索」可单独检索，不带聊天历史、记忆或附件。详见[咕嘎 Agent 运行时](docs/ai-agent-runtime.md)和[公开验收规范与发布范围](docs/ai-agent-acceptance.md)。
  - 试试「下周哪天下午有空」或「用 HTML 做一份复习计划」。空闲查询以 08:00–22:00 为范围。HTML 预览在应用内限制联网，导出的源码在其他浏览器中打开时不受应用限制。
  - 完整版内置 8 项技能（自由对话、识别课表、处理调课、查询日程、查找空闲、考试助手、复习规划、课时统计），按提问内容在本地自动匹配，不额外调用模型；点右上角「··· → 技能」可查看各技能权限或按需开关，配置页中可独立控制各项能力权限（自由对话同样受限），展开回复顶部的「已完成」可查看本轮命中的技能、查询记录与记忆引用。
  - **记忆授权**。「本次允许」仅限一轮请求及其工具调用。周期整理需要单独开启并选择「始终允许此服务商」，会额外发送当前会话中符合条件的用户原文和相关记忆，可能产生费用。「咕嘎 AI」里可开关记忆，进入「管理记忆」可查看、编辑或删除条目。点右上角「更多设置」可调整自动记忆和周期整理，也可重置服务商记忆授权。
  - **写入与确认**。自动提取和周期整理分别设置。自动提案需通过本地保守事实证据校验（支持单句多事实与带条件偏好，保存原始用户陈述作为证据并拦截否定反转与跨分句拼凑）。模型直接编辑、合并或删除已有条目时，先在回复下方查看差异再确认。确认卡仅在内存保留 5 分钟，离开助手、切换会话或权限变化会使其失效。全局记忆可跨课表使用，课表和会话记忆仅在各自范围内召回。
  - 完整版支持双层长期记忆（核心用户画像与情景/任务记忆）：支持总开关、自动记忆开关与可选的周期对话整理（默认关闭，仅前台对话达到设定轮数时触发）；支持全局与当前课表作用域隔离、目录路径分类、置顶与锁定保护、修改历史、修订校验撤销及 `.gugamem` 独立口令加密迁移（Argon2id + AES-256-GCM）。首次向新服务商发送记忆会单独请求授权。应用在本地筛查敏感信息。记忆与会话记录均加密存于本机、不进课表备份。删除记忆与删除聊天记录是独立操作，清理应用数据不能删除第三方 AI 服务商已保存的数据。点右上角「··· → 临时对话」可开启不读记忆、不写记忆、不保存记录、卡片状态纯内存的临时对话。
  - 新版图解使用 `guga` 组件语言，兼容旧版 `guga-ui` 图解。应用在本机检查语法、运行结果和布局。遇到错误时，在隐私与预算允许的情况下，每轮最多向模型发送一次修复请求，包含出错的图解源码和诊断信息。
  - 完整版还支持离线沙盒 HTML 预览和 `guga-card` 业务卡片，包括空闲时段、考试倒计时、当日课表、复习计划、任务清单和课时统计。侧栏「复习计划」会检查计划内部及与真实课表之间的冲突，完成进度保存在本机。
  - 会话按课表保存在本机，独立于课表存档。点历史图标可切换、改名或删除。点右上角「··· → 上下文」管理上下文。接口的高级设置可自定义上下文窗口长度。清空上下文保留本地记录。完整版可在上下文面板开启本次打开期间自动压缩，并将触发比例设为 25%–95%（默认 75%）；压缩会调用当前模型生成摘要，保留最近两轮，可能产生额外费用。

所有导入都先出预览：列出课程、排课、学期、作息、开学日期和解析问题，核对确认后才写入当前课表或新课表。

### 提醒、小组件与日历

- 课前提醒，可选提前分钟数。
- 常驻提醒：Android 为通知栏卡片，课前 15 分钟起在 Android 16 上升级为状态栏实时倒计时，最后一分钟逐秒显示；iOS 为锁屏实时活动和灵动岛。
- 桌面可分别添加「今日课表」和「近期考试」，点按可打开本周课表和本学期考试。Android 各有 4×2 与 2×2 两种尺寸，iOS 另有锁屏「下一节课」。
- 同步到系统日历：写入独立的「咕嘎课程表」日历，关闭同步即整本删除，不碰你的其他日程。

### 外观

- 深浅色手动切换或跟随系统，界面主色可选。
- 课表背景图：调整位置、壁纸取色、遮罩与模糊。
- 课程块颜色、透明度、行高、文字颜色和字号都能调。

### 分享与备份

「分享课表」可导出完整备份、课程明细 JSON、CSV（按 WakeUp 课程表模板，可直接导进 WakeUp）、ICS 和本周课表图片。换手机或卸载前导出一份完整备份，导入时会恢复为一张新课表。

## 支持的学校

内置 **329** 个学校入口、315 个不同的适配脚本，来自 [拾光课程表](https://github.com/ShiGuangSchedule/shiguang_warehouse)、[南哪课表](https://github.com/WheretoSleepinNJU/NJU-Class-Shedule-Flutter) 的开源适配和本项目自有适配。其中 327 个入口通过 Android 离线启动冒烟测试，15 个入口另用合成课表核对了解析结果。

- [逐项学校矩阵](docs/school-matrix.md)：每个入口的来源、教务类型和验证状态
- [校外可达性](docs/school-reachability.md)：部分学校只允许校内或国内网络访问
- [逐脚本静态审计](docs/adapter-audit.tsv)

找不到你的学校？先试「用教务网址导入」；仍然不行，欢迎提 Issue 附上教务系统类型和登录页地址，或参照[参与适配](#参与适配)提交 PR。

## 隐私

- **课表本地保存**：无需注册，课表保存在 App 私有目录，不自动同步到云端。主动使用 AI 时的数据范围见下文。
- **教务登录**：登录在系统 WebView 中完成。自愿开启自动填入后，学号和密码保存在本机系统安全存储，仅填入绑定学校登记的 HTTPS 登录页面，交由学校网页处理。关闭开关不会删除记录，可在「设置 → 学校 → 学号密码」清除。凭据不进入课表存档或 AI 对话。每张课表的学校登录相互隔离，可随时「断开学校连接」。
- **适配有内置兜底**：两个发行版都内置完整学校适配。GitHub 完整版可从维护者发布源手动下载经过签名与摘要校验的适配资源；应用商店版只使用随包脚本。桥接代码始终随包发布。
- **网络请求透明**：联网发生在打开教务、加载学校官网图标、完整版检查更新/手动下载适配，以及主动使用咕嘎 AI 时。完整版「设置 → 自动检查更新」默认开启：首次安装/升级启动跳过，之后前台成功检查间隔 24 小时，失败后 6 小时可重试，只提醒、不自动下载。可随时关闭，进入后台会取消请求。更新只请求 GitHub 及构建时内置的镜像，不发送课表、学校选择、账号或设备标识；服务器仍可看到 IP 和请求文件名。完整版对话会将消息、选中的附件、对话上下文及模型按需查询的课程和考试信息发送到所选接口。图片只在当前轮发送，文本附件内容会留在对话中。外部 AI 提示词含课程与考试安排，请在分享前核对。API Key 存在系统钥匙串，不进课表文件或备份。iOS 的远程适配与自动检查须完成平台验收后再开放。
- **权限按需申请**：通知、精确闹钟、日历都在你打开对应功能时才申请。

更细的存储、会话隔离和证书处理见 [技术说明](docs/technical-notes.md)。

## 常见问题

<details>
<summary>学校页面打不开、一直转圈？</summary>

很多学校教务只允许校园网或学校 VPN 访问。连上后在错误页点重试即可；具体哪些学校有限制见 [校外可达性](docs/school-reachability.md)。如果错误页提示证书问题，说明学校证书本身有误，App 出于安全不会放行。
</details>

<details>
<summary>导入后开学日期或周次不对？</summary>

部分教务不返回开学日期，预览时会要求你核对。导入后也可以在「设置 → 开学第一周」修改。
</details>

<details>
<summary>学校调课了，要重新导入吗？</summary>

不用。在课程详情里直接调课、停课或换教室，或把调课通知截图交给 AI 识别。这些都记成调整，重新从教务刷新时也会保留。
</details>

<details>
<summary>换手机怎么迁移课表？</summary>

在旧手机「分享课表」导出完整备份，新手机「导入 → 从文件导入」选这个文件即可。
</details>

<details>
<summary>为什么上课时 iOS 的实时活动没换到下一节？</summary>

iOS 只允许 App 在前台时开始和更新实时活动。下课后打开一次咕嘎，就会切到下一节课。
</details>

<details>
<summary>咕嘎 AI 要钱吗？</summary>

咕嘎本身不提供 AI 服务。应用商店版通过复制提示词使用你常用的任意 AI；完整版使用你自己填写的接口和 API Key，费用由对应服务商收取。
</details>

## 参与适配

学校适配是一段在教务页面里运行的 JavaScript，读取课表后交给咕嘎的导入预览。新增一所学校大致需要：

1. 把脚本放进 `assets/adapters/`。来自拾光的脚本按 `sg-<目录小写>--<文件名>` 命名，文件头注明本地适配，入口返回导入流程的 Promise。
2. 在 [`assets/schools.json`](assets/schools.json) 登记学校、入口地址、脚本和允许的认证域。
3. 同步上游时更新 [`assets/licenses/adapter-sources.txt`](assets/licenses/adapter-sources.txt) 的固定提交与数量，以及 `tool/audit_apk.py` 和原生测试里的入口总数。
4. 重新生成静态审计：`node tool/audit_adapters.cjs > docs/adapter-audit.tsv`。

完整版学校资源的打包、签名、镜像配置与验证步骤见 [适配更新维护说明](docs/adapter-updates.md)。资源发布与 App 发布分开，首次公开发布前必须配置维护者公钥并完成国内镜像实测。

## 开发与构建

环境：Flutter 3.41.8、Dart 3.11.5、JDK 21。应用标识 `app.guga.schedule`，Android 最低 API 24，当前预发布版本 2.0.1-beta.1+2013。

```sh
flutter pub get
flutter analyze
flutter test --reporter expanded
node --test tool/test_sylu_adapter.cjs   # 沈理适配脚本的周次解析，不需要手机
flutter pub deps --style=compact
```

### 打包 Android

```sh
# 一次打出应用商店版与完整版并逐个审计，产物在 build/editions/
python tool/build_editions.py --update-config E:/private/guga-update-public.json  # 加 --all-abi 打含全部架构的通用包

# 或手动构建
flutter build apk --release
python tool/audit_apk.py
flutter build apk --release --split-per-abi --target-platform android-arm64
python tool/audit_apk.py build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
flutter build apk --release --split-per-abi --target-platform android-arm64 --dart-define=GUGA_EDITION=full --dart-define-from-file=E:/private/guga-update-public.json
python tool/audit_apk.py build/app/outputs/flutter-apk/app-arm64-v8a-release.apk --full --update-config E:/private/guga-update-public.json
```

- 产物在 `build/app/outputs/flutter-apk/`：`app-arm64-v8a-release.apk` 供手机安装，`app-release.apk` 含全部架构。
- 不加 `GUGA_EDITION` 为应用商店版，加 `--dart-define=GUGA_EDITION=full` 为 GitHub 完整版。
- `tool/audit_apk.py` 核对包内资源、学校目录数量、禁用依赖和 AI 接口分版：默认按应用商店版检查，包里出现调用模型的代码即失败；加 `--full` 检查完整版确实带上接口。
- 完整版 release 必须配置有效的 Ed25519 公钥；双版脚本、Android/iOS 直接构建入口与 APK 审计都会校验。公开配置格式见 [适配更新维护说明](docs/adapter-updates.md)，文件只含公钥，不含签名私钥。iOS CI 需设置仓库变量 `GUGA_ADAPTER_PUBLIC_KEY`。
- release 包使用 `android/key.properties` 指向的正式签名，该文件和密钥库都不进仓库。没有它时退回调试签名，只能本机安装验证，不能上架。

### 自动发布

推送 `v1.2.3` 这样的版本标签后，[Release](.github/workflows/release.yml) 会并行运行测试，构建完整版（`full`）和应用商店版（`store`）。每个发行版生成正式签名的 Android arm64 和通用 APK，以及未签名的 iOS IPA。测试通过且六个安装包都通过校验后，一起发布到 GitHub Release。App 里的「检查更新」读的就是这里。

```sh
# 1. 同时改 pubspec.yaml 的 version 和 lib/app_info.dart 的 appVersion / appBuild，提交并推送
# 2. 打附注标签，标签说明就是 App 更新弹窗里显示的更新说明
git tag -a v1.0.1 -m "修复沈理「第N周」周次识别"
git push origin v1.0.1
```

- 标签必须和 pubspec 版本一致，否则发布失败。带后缀的标签（如 `v1.1.0-beta.1`）发成预发布，App 不会提示。
- 首次使用前在仓库 Settings → Secrets and variables → Actions 配置：secrets `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`，variable `GUGA_ADAPTER_PUBLIC_KEY`。
- 发布前会检查 APK 不是调试签名，并附上 `SHA256SUMS.txt`。

### Android 学校冒烟测试

原生采集夹具用 Android System WebView 和内存响应逐个启动学校入口。连接模拟器后在 `android/` 下执行（覆盖安装，保留设备上的课表）：

```powershell
.\gradlew.bat :app:assembleDebug :app:assembleDebugAndroidTest
adb install -r -t ../build/app/outputs/apk/debug/app-debug.apk
adb install -r -t ../build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb shell am instrument -w -e class app.guga.schedule.SchoolCaptureTest app.guga.schedule.test/androidx.test.runner.AndroidJUnitRunner
```

### iOS

打开 `ios/Runner.xcworkspace`，为 Runner 和 CourseScheduleWidget 两个 target 选择同一开发团队，并启用 App Group `group.app.guga.schedule`。也可以推送到 `ios-ipa` 分支或手动运行 [`.github/workflows/ios.yml`](.github/workflows/ios.yml)，由 GitHub Actions（macOS 15）产出未签名 IPA。

### 项目结构

| 目录 | 内容 |
| --- | --- |
| `lib/` | 今天、课表、咕嘎 AI 和设置，支持切换 AI 与导入入口的玻璃底栏 |
| `lib/features/` | 学校导入流程、课表工作簿与文件导入导出 |
| `packages/timetable/` | 课表核心：模型、周视图、编辑与调课、作息与提醒投影，见 [包说明](packages/timetable/README.md) |
| `assets/adapters/` | 随包的学校适配脚本 |
| `shaders/` | 液态玻璃着色器 |
| `tool/` | 打包、APK 审计和适配脚本审计工具 |
| [`docs/`](docs/README.md) | 文档索引、生成式界面与记忆验证进度、学校适配维护和历次验收记录 |

## 致谢与许可

咕嘎课程表的代码以 [MIT](LICENSE) 许可发布。下列第三方内容沿用各自许可，许可全文随包放在 [assets/licenses](assets/licenses)，App 内「设置 → 第三方许可」可查看。

| 内容 | 来源 | 许可 | 本仓库位置 |
| --- | --- | --- | --- |
| 学校适配，310 个入口、299 个脚本 | [ShiGuangSchedule/shiguang_warehouse](https://github.com/ShiGuangSchedule/shiguang_warehouse/tree/a7d7dde8b8e853bae00b8488eabd5a56fe89a86e)，固定提交 `a7d7dde` | MIT | `assets/adapters/sg-*.js` |
| 南哪课表解析脚本，13 个入口 | [WheretoSleepinNJU/NJU-Class-Shedule-Flutter](https://github.com/WheretoSleepinNJU/NJU-Class-Shedule-Flutter/tree/03ae14ef2799089248b930d8797e72869f8f9639)，固定提交 `03ae14e` | Apache-2.0 | `assets/adapters/nju-*.js` |
| 沈阳理工大学、遵义医科大学适配 | 本项目 | MIT | `assets/adapters/sylu.js`、`zmu.js` |
| 河南工学院青果教务适配 | 本项目，课表解析改编自拾光 `TSU/tsu_01.js` | MIT | `assets/adapters/hait.js` |
| 液态玻璃折射与光谱色散 | [Kyant0/AndroidLiquidGlass](https://github.com/Kyant0/AndroidLiquidGlass)，Copyright 2025 Kyant | Apache-2.0 | `shaders/guga_glass.frag`、`shaders/guga_switch.frag` |
| 果冻弹簧动效与方向性菲涅尔光照 | [ruiqichenbiec/design-systems](https://github.com/ruiqichenbiec/design-systems/tree/7a424c93b9be13cf835b91ea67495fec2ec0584e)，Copyright 2026 DayDreamInAReverie | MIT | `lib/glass/dynamics.dart`、上述两个着色器 |
| 导航栏透明光学 | 作者本人的 [zhouwu97/yunkao](https://github.com/zhouwu97/yunkao/tree/6578d132b3ee3ecc85b3f329afdc7c7797b53390)，固定提交 `6578d13`；光学算法来自上面两项，版权声明随之保留 | MIT | `shaders/guga_glass.frag` |
| 玻璃底栏的渲染与按压手感 | 作者本人的液态玻璃组件 | MIT | `lib/glass/glass_bar.dart` |
| 开屏字体 站酷快乐体、Poppins（子集） | The ZCOOL KuaiLe Project Authors、The Poppins Project Authors | SIL OFL 1.1 | `assets/fonts/` |

两个着色器与动效代码的文件头写明了改编范围。其他学校的校徽不随包分发，App 在本机从学校官网读取网站图标。
