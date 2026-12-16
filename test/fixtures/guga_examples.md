```guga
{@state m = 4}
{@state n = 4}
{@state k = 0}
{@const dp = Array.from({length: m}, (_, i) => Array.from({length: n}, (_, j) =>
    Math.round(Array.from({length: i}, (_, t) => (j + t + 1) / (t + 1)).reduce((a, b) => a * b, 1))))}
{@const r = Math.floor(k / n)}
{@const c = k % n}
<card title="动态规划 · 网格路径" subtitle="从左上角出发，每次只能向右或向下">
  <slider label="行数" bind:value={m} min={2} max={5} onChange={() => k = 0}/>
  <slider label="列数" bind:value={n} min={2} max={5} onChange={() => k = 0}/>
  <svg viewBox="0 0 340 240">
    {#each dp as row, i}
      {#each row as v, j}
        <rect x={20 + j * 76} y={10 + i * 56} width="68" height="48" rx="6"
              fill={i == r && j == c ? "green" : (i == r - 1 && j == c) || (i == r && j == c - 1) ? "blue" : "gray"}
              opacity={i * n + j <= k ? 0.25 : 0.06}/>
        <text x={54 + j * 76} y={34 + i * 56}>{i * n + j <= k ? v : "?"}</text>
      {/each}
    {/each}
  </svg>
  {#if r == 0 || c == 0}
    <math value={`dp[${r}][${c}] = 1`}/>
  {:else}
    <math value={`dp[${r}][${c}] = dp[${r-1}][${c}] + dp[${r}][${c-1}] = ${dp[r-1][c]} + ${dp[r][c-1]} = ${dp[r][c]}`}/>
  {/if}
  <stepper label={`第 ${k + 1} / ${m * n} 个状态`} bind:value={k} min={0} max={m * n - 1}/>
</card>
```

```guga
{@state F1 = 20}
{@state L1 = 2}
{@state L2 = 3}
{@const F2 = F1 * L1 / L2}
<card title="杠杆平衡">
  <svg viewBox="0 0 340 150">
    <rect x="10" y="80" width="320" height="8" rx="3" fill="gray"/>
    <polygon points="157,120 170,88 183,120" fill="gray" opacity="0.4"/>
    <arrow from={[170 - L1 * 30, 25]} to={[170 - L1 * 30, 76]} color="blue" label={`${F1} N`}/>
    <arrow from={[170 + L2 * 30, 25]} to={[170 + L2 * 30, 76]} color="green" label={`${F2.toFixed(1)} N`}/>
  </svg>
  <slider label="左侧作用力" unit="N" bind:value={F1} min={5} max={50} step={5}/>
  <slider label="左侧力臂" unit="m" bind:value={L1} min={1} max={5} step={0.5}/>
  <slider label="右侧力臂" unit="m" bind:value={L2} min={1} max={5} step={0.5}/>
  <grid columns={2}>
    <metric label="左侧力矩" value={F1 * L1} unit="N·m"/>
    <metric label="平衡所需力" value={F2} unit="N" digits={2} color="green"/>
  </grid>
  <math value={`F_2 = \\frac{F_1 L_1}{L_2} = \\frac{${F1} \\times ${L1}}{${L2}}`}/>
</card>
```
