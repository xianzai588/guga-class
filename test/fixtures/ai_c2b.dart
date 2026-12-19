/// C1 和 C2-0 逐包对照允许的共享系统提示增量，独立于产品代码。
const lookupHint =
    '历史可能不全。依据够就直答，追问缺依据且能回查时才申请。目录不作证，多候选先问。无法核实就说明限制或请用户定位，勿断言从未说过。改旧图须有唯一原件，只改指定处。';

String withLookupHint(String packet) =>
    packet.replaceFirst('可用 Markdown。', '可用 Markdown。$lookupHint');
