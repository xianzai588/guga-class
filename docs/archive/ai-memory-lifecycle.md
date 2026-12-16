# 长期记忆的证据与遗忘

> 已归档，不具实施效力。当前依据见[文档索引](../README.md)。

## 设计选择

[Mem0 的接口说明](https://docs.mem0.ai/llms.txt)和[记忆服务实现](https://github.com/mem0ai/mem0/blob/main/mem0/memory/main.py)分别处理指定记录的更新、删除和指定范围的清除。[Hindsight 的接口](https://api.hindsight.vectorize.io/docs)与[存储引擎](https://github.com/vectorize-io/hindsight/blob/main/hindsight-api-slim/hindsight_api/engine/memory_engine.py)将归纳结果与来源关联，允许追溯证据。两者的仓库根许可分别为 [Apache-2.0](https://github.com/mem0ai/mem0/blob/main/LICENSE) 和 [MIT](https://github.com/vectorize-io/hindsight/blob/main/LICENSE)。本项目借鉴记录身份、引用来源和更新顺序设计，继续使用本机 AES-GCM 存储，未接入这两个服务或增加外部检索依赖。

## 证据如何生效

1. 正常对话的模型候选、原生记忆工具和周期整理都经过本地证据检查。核验以用户原话为准，模型不能自行填写证据。原句含敏感信息时不保存引用。针对跨分句拼接、否定反转、词序改变和部分词语匹配的提案使用保守策略。纯英文归纳优先保留原句或完整分句。
2. 周期整理只使用当前服务商获得授权的用户发言，过滤附件、卡片、网页、角色场景、敏感信息和失败消息。查找证据时保留发言时间、会话、原句及消息位置，按发言顺序从新到旧归并。发送前和写入时检查会话、授权及原话是否变化。
3. 相同条件下的过时证据不能推翻已纠正的记录。同一次发言可以包含不同适用条件下的多条事实。重复候选不产生新版本。手动改写不会沿用旧引文替新结论作证。
4. 删除单条、按会话清除、批量删除、撤销新增和清空记忆都会推进本机的时间边界。周期整理时，所有会话中早于或等于边界的旧发言及缺时间的旧消息都不能再用于自动提取。在途请求也要以最新边界核查。边界保存在加密文件内，不含文字，独立于为期 90 天的内容指纹。清空后仅留下时间边界，不保留旧正文、删除指纹或旧快照。明确要求重新记住的内容仍可写入。
5. 仅靠候选正文哈希无法阻止同义改写。采用跨会话的时间边界后，删除前尚未整理的其他旧发言也不会再自动提取，已有的其他记忆不会消失。版本与时间边界均参与旧批准校验。删除本地记忆不会删除聊天记录、外部服务商已经收到的内容或手动导出的备份。

## 验证

`flutter test --no-pub --dart-define=GUGA_EDITION=full test/ai_memory_retention_test.dart test/ai_memory_review_test.dart test/ai_security_and_memory_v2_test.dart test/ai_memory_test.dart test/ai_memory_portability_test.dart`

去掉发行参数可检查商店版。回归使用临时目录和测试密钥，覆盖加密文件重读、快照、删除后跨会话回放、服务商返回期间清空、原文编辑、重复和互斥条件、时序纠错及当前消息的新事实。候选回复来自测试边界的替代调用，不能证明模型的自主提取率。自然语言核验仍有漏判和误判风险。跨设备真机迁移、实际服务商表现和未公开样本的准确率需要独立测量。
