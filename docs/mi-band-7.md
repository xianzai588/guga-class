# 小米手环 7 · 课前提醒与离线倒计时

适用于小米手环 7，未针对 7 Pro 适配。1.3.0 有实体手环操作后重启的反馈，请停止使用旧包。1.7.0 加入考试日程，加粗课程进度条，保留原有倒计时布局和外环。尚未在报告重启的设备上复测。

## 只需要课前振动

**可以不安装手环小程序。** 在手机咕嘎的「设置 → 手环与课表」选择小米手环 7，点「自动提醒 → 课程和考试」。提前时间在「设置 → 提醒时间」中调整。用当前配对的手环应用开启应用通知，勾选使用的「咕嘎课程表」或「咕嘎手环版」。保持手机和手环连接，在咕嘎点「测试手环通知」，锁屏等待 5 秒。

手机上要能收到通知，手环勿扰模式可能抑制振动。具体设置请参阅[小米手环 7 常见问题](https://www.mi.com/hk/support/faq/details/KA-18845/)。选择「仅课程」会停用考试提醒。手环小程序只在打开时显示课程和考试，退出后不会自行唤醒或振动。

## 在手环上看倒计时

![从左到右为原版今天页、手环倒计时和上滑后的课程时间轴](screenshots/mi-band-7.png)

- 打开即显示当前或下一项的时间、课名、地点和剩余时间。计时以北京时间为准，每分钟更新。考试和课程同时进行时，倒计时优先显示考试。
- **上滑**查看今天的课程和考试，每页两项，继续上滑翻页。有后续考试时，末页会提示「上滑看考试」。当天没课或最后一节课结束后，若有未结束的考试，上滑直接进入「考试日程」。停留在列表时也会自动切换，每页两场，显示日期、起止时间、科目和考场。**下滑**逐页返回倒计时。横向手势由系统处理。无需点击。若设备没有提供完整的手势接口，仅显示倒计时。
- **紫色外圈**　沿用[超级岛](../android/app/src/main/kotlin/app/guga/schedule/NextClassService.kt)的灰色底轨和紫色进度。课前 15 分钟开始顺时针填充。开课后从顶部重新开始，按整节课的实际时长前进。考试沿用同一规则。
- **课程色进度条**　沿用[手机「今天」页](../lib/today_page.dart)的主卡，保留状态标签、色条和纸飞机。课前 15 分钟内及上课或考试期间，卡内横条与外圈同步显示已用时间占比。例如，14:50 至 16:30 的课在 15:54 还剩 36 分钟，横条和外圈均走到 64%。
- **今日课程**　用彩色节点连接课次，颜色取自手机深色课表。手环上长课名最多显示 7 个字符，地点最多 8 个字符，优先保留教室号。完整周课表和详情保留在手机上。
- **省电**　小程序沿用手环的自动熄屏设置，不主动唤醒屏幕，不请求常亮。倒计时只在课次切换等时间节点重新查课表，平时按分钟更新变化的文字、进度条及外圈上发生变化的部分。停在列表时仅在最后一节下课、考试结束或换日等节点更新。

![示例包的课前、课中和明天上课前模拟画面](screenshots/mi-band-7-countdown.png)

以上是示例包的模拟画面。字体、手势和设备稳定性以实际固件为准。如再次出现重启，请停止打开小程序，可继续使用手机通知。

## 安装或更新离线小程序

1. 在手机上使用本分支构建的咕嘎。独立测试版「咕嘎手环版」与原版分别存储数据。已有课表可从原版「设置 → 课表与存档」左滑课表，选择「分享 → 咕嘎存档」，再在测试版同页选择「从其他位置导入…」。
2. 在测试版「设置 → 手环与课表 → 小米 / REDMI → 小米手环 7」选择「导出手环应用 BIN」，保存到手机或分享 `课表名-band7-1.7.bin`。也可在「课表与存档」左滑其他课表，点「分享 → 分享至手环」。文件里有明文课名、教室、考试科目、地点和时间，请勿公开上传。
3. 通过支持小米手环 7 **小程序安装**的工具（例如米坛的表盘自定义工具）选取该文件并传输。先核对设备型号、应用名和可能的覆盖提示。如果工具只能刷固件，请停止。具体入口和兼容性取决于工具版本和手环固件，可参考[米坛安装教程](https://www.bandbbs.cn/threads/5237/)。
4. 更新手机 APK 后要重新导出并安装手环包。1.7.0 继续使用应用 ID `38717`，覆盖同 ID 的上一张课表。课表有变化时需要重新导出，没有蓝牙自动同步。

## 从电脑生成

在仓库根目录运行。需要与[主项目](../README.md#开发与构建)相同的 Flutter 环境。电脑和手机共用同一个打包函数。下列命令把输出写入已被 Git 忽略的 `output/`，重复执行会替换同名文件。

```powershell
$env:PUB_HOSTED_URL = "https://pub.flutter-io.cn"
flutter pub get --enforce-lockfile

# 示例课表，以本周为第十二周，输出 output/guga-band7-demo.bin
flutter test --no-pub tool/mi_band_7_test.dart

# 个人课表，输入原版导出的咕嘎存档，输出 output/guga-band7.bin
flutter test --no-pub --dart-define="GUGA_ARCHIVE=C:\课表\我的课表.guga.json" tool/mi_band_7_test.dart
```

## 构建和验证

常规 Flutter 构建保留原应用名和包名。要与原版并存，在已配置 Android SDK 和 JDK 的环境下，从仓库根目录执行以下命令。独立版包名为 `app.guga.schedule.band7`。没有正式密钥时使用本机调试签名，仅供测试。

```powershell
flutter build apk --config-only --no-pub --release --target-platform android-arm64
Push-Location android
.\gradlew.bat -PgugaBandPreview=true -Ptarget-platform=android-arm64 -Psplit-per-abi=true -Ptarget=lib/main.dart -Ptree-shake-icons=true assembleRelease
Pop-Location
# 安装包在 build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

在仓库根目录检查导出、分享菜单和手环页面逻辑。

```powershell
flutter test --no-pub test/mi_band_7_test.dart test/widget_test.dart
node --test tool/mi_band_7.test.cjs
```

- `lib/platform/wear_schedule.dart` 用 `courseOccurrences` 在手机端处理调课、停课、改名和日期作息，再合并考试。每个课次存为 11 位三十六进制字符串，依次为开始分钟数、时长和标签索引（6、3、2 位）。标签只含短课名、地点、考试标志和颜色。导出数据上限为 12 KiB、128 个不同标签，超限会报错。
- `assets/mi_band_7/` 包含设备入口、清单和页面。手机把原图标绘制为 100 × 100 的透明圆形 TGA-32，设备包内命名为 `assets/icon.png`。[纸飞机](../lib/sky_card.dart)由手机在导出时用原版的 SkyFlightPainter 绘制为 52 × 42 像素的小图，同色课程共用一张，手环只使用一个图片控件。包结构参考 [Smart Band 7 开发说明](https://mmk.pw/en/posts/sb7_dev/)。
- 设备端用 [TIME](https://docs.zepp.com/docs/1.0/reference/device-app-api/hmSensor/sensorId/TIME/) 的分钟事件更新文字，用 [Zepp OS 1.0 手势接口](https://docs.zepp.com/zh-cn/docs/1.0/reference/device-app-api/hmApp/gestureEvent/registerGestureEvent/) 处理上滑和下滑。两种布局复用固定的 27 个控件，翻页时不创建、不删除控件。退出时注销监听。Node 测试覆盖 10,000 次模拟滑动、500 次重复打开、跨天和退出后的旧回调。
- 在一节 100 分钟的课里模拟连续停留 60 分钟，倒计时更新 120 次文字，另外更新进度条、环的端点和变化的线段。停在同一天的今日课程页时，控件更新 0 次。两者在该时段内均不重复解码课次。这些数据只反映脚本工作量，实际耗电和稳定性需在手环上测量。
