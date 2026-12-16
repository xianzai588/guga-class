# 咕嘎本地 Agent 性能基准

在仓库根目录、Flutter 依赖已就绪的情况下手动运行。基准只使用生成数据、临时目录和随机测试密钥，不访问用户会话、不连接模型或搜索服务。文件不使用默认测试发现命名，以便基准可以单独运行，避免与功能测试互相抢占资源。

```powershell
New-Item -ItemType Directory -Force -Path build/ai4
flutter test --no-pub --reporter expanded --dart-define=GUGA_EDITION=full test/benchmarks/agent_local_benchmark.dart *>build/ai4/benchmark.log
```

每行 JSON 的 `us` 保存所有测次，单位为微秒，包含首次执行和抖动。p50 和 p95 采用最近秩，不做去极值处理。样本较少时 p95 可与最大值相同。单次挂载只报告一次观察。更换 `--dart-define=GUGA_BENCH_SEED=645213` 可生成另一批文本和坐标。建议保留每轮记录，说明硬件、系统、工具链和后台负载。

| 测项 | 测量范围 |
| --- | --- |
| 历史 | 随机生成 1,200 组问答，追加新问题。按 4,096 个估算 Token 的历史预算执行实际窗口选择，复查原编号、新问题和历史体积 |
| 读写 | 5 轮 AES-256-GCM 会话保存与重新加载，包括文件 I/O、序列化、隔离线程传输和校验，验证往返完整性。临时密钥由测试直接提供，未测设备钥匙串 |
| 记忆 | 对 100、1,000、5,000 条语料分别执行分层检索，验证命中预期记录。语料构造时间不计入召回耗时 |
| 图形 | 分别解析 48 个 SVG 圆、32 个矢量原语，挂载 Flutter 控件，触发 90 次滑块回调并逐次 pump，检查值与首尾图像确有变化。PNG 编码及文件写入不计入 pump |
| 内存 | 每项结束读取测试进程 RSS 及进程生命周期峰值，单位为字节。包含 Flutter 引擎、JIT、测试宿主、缓存和 GC 影响，不能据此推导单个组件的独占内存 |

图像保存在 `build/ai4/bench-*.png`。测试框架默认使用 Ahem 占位字体。需要核对可读中文时可指定本机已安装的字体，图像将单独写入 `build/ai4/font/`，不复制字体文件。例如在已安装微软雅黑的 Windows 上运行以下命令。

```powershell
flutter test --no-pub --reporter expanded --dart-define=GUGA_EDITION=full --dart-define=GUGA_BENCH_SEED=645213 --dart-define=GUGA_BENCH_FONT=C:/Windows/Fonts/msyh.ttc test/benchmarks/agent_local_benchmark.dart *>build/ai4/benchmark-font.log
```

主机测试包含 Debug 断言。滑块测量从真实控件的 `onChanged` 到 Flutter 测试绑定完成一次更新，每轮合成时钟前进 16 ms。该结果无法证明手机 GPU 栅格化耗时、实际刷新率、触摸延迟、模型首字时间或真实多工具任务延迟。发布前仍需在对应平台以 Profile / Release 制品独立测量。
