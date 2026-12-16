For a projectile that **lands at the same height it was launched**, the range increases with launch angle up to **45°**, then decreases. A steeper launch gives more time in the air—but less horizontal speed.

Adjust the angle below to see those effects compete. The launch speed is fixed at **20 m/s**, with gravity \(g=9.81\ \text{m/s}^2\) and **no air resistance**.

```guga
{@state angle=35}
{@const speed=20}
{@const g=9.81}
{@const theta=angle*Math.PI/180}
{@const vx=speed*Math.cos(theta)}
{@const vy=speed*Math.sin(theta)}
{@const time=2*vy/g}
{@const range=vx*time}
{@const height=vy*vy/(2*g)}
{@const points=Array.from({length:81},(_,i)=>{ return: 0 })}
```
