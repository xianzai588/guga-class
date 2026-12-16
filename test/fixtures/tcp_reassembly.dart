// 模拟模型流式返回的图解。仅供正式聊天入口的离线回归使用。
const tcpReassembly = r'''
{@state step = 0}
{@const stages = ["两段数据依次发出", "后半段先到，暂存等待", "前半段补齐，按序交付"]}
<card gap={12}>
  <row align="center">
    <title>TCP 如何按序交付？</title><spacer/><caption>{step + 1} / 3</caption>
  </row>
  <svg viewBox="0 0 340 170">
    <text x={38} y={18} textAnchor="middle" fontSize={15}>发送方</text>
    <text x={302} y={18} textAnchor="middle" fontSize={15}>接收方</text>
    {#each [38,302] as x}
      <line x1={x} x2={x} y1={34} y2={164} stroke="currentColor" opacity={0.28}/>
    {/each}
    <text x={176} y={48} textAnchor="middle" fontSize={14}>① 你好 · 字节 1–6</text>
    <text x={150} y={151} textAnchor="middle" fontSize={14}>② 世界 · 字节 7–12</text>
    <arrow from={[38,43]} to={[302,149]} color="#508af5" strokeWidth={2.4}/>
    <arrow from={[38,111]} to={[302,85]} color="#12a182" strokeWidth={2.4}/>
    <circle cx={38} cy={43} r={4} fill="#508af5"/>
    <circle cx={38} cy={111} r={4} fill="#12a182"/>
    {#if step >= 1}<circle cx={302} cy={85} r={6} fill="#12a182"/>{/if}
    {#if step >= 2}<circle cx={302} cy={149} r={6} fill="#508af5"/>{/if}
  </svg>
  <text weight="medium">{stages[step]}</text>
  <grid columns={2} gap={8}>
    {#each ["你好","世界"] as word,i}
      <box background="surface-secondary" padding={10} radius="md" align="center">
        <caption>{i === 0 ? "字节 1–6" : "字节 7–12"}</caption>
        <title color={step + i >= 2 ? "success" : "secondary"}>{step + i >= 2 ? word : "等待中"}</title>
      </box>
    {/each}
  </grid>
  <caption>{step === 2 ? "应用按顺序读到「你好世界」。" : "前面的字节还没到，应用暂时读不到这条消息。"}</caption>
  <row gap={10}>
    <button block variant="outline" disabled={step === 0} onClick={()=>step=step-1}>上一步</button>
    <button block onClick={()=>step=(step+1)%3}>{step === 2 ? "再看一遍" : "下一步"}</button>
  </row>
</card>''';
