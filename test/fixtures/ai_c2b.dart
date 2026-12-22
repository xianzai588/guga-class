/// C1 和 C2-0 逐包对照允许的共享系统提示增量，独立于产品代码。
const lookupHint =
    '历史可能不全。依据够就直答，追问缺依据且能回查时才申请。目录不作证，多候选先问。无法核实就说明限制或请用户定位，勿断言从未说过。改旧图须有唯一原件，只改指定处。';

String withLookupHint(String packet) =>
    packet.replaceFirst('可用 Markdown。', '可用 Markdown。$lookupHint');

/// M1 只给 read_context 加了续读参数。对照旧记录前还原这两处，其他字节不变。
String beforeCursor(String raw) {
  for (final added in const [
    '，有 next 时用 from 接着读，0 为开头',
    r',"from":{"type":"integer","minimum":0}',
  ]) {
    if (added.allMatches(raw).length != 1) {
      throw StateError('续读参数应恰好出现一次');
    }
    raw = raw.replaceFirst(added, '');
  }
  return raw;
}
