import sim, ai2, sys, functools
from collections import Counter
BASE_BR = list(sim.BR)
EXTRA = {'none': [], '+2inf': [(3,9,'inf'),(8,9,'inf')], '+3inf': [(3,9,'inf'),(8,9,'inf'),(1,10,'inf')]}
def run(br_ai, ge_ai, N):
    res=Counter(); t=[]
    for seed in range(N):
        g=sim.Game(seed)
        while not g.winner and g.turn<=80: g.apply((br_ai if g.active=='br' else ge_ai)(g))
        res[g.winner or 'draw']+=1; t.append(g.turn)
    t.sort(); return dict(res), t[N//2]
for spec in sys.argv[1:]:
    extra, slot = spec.split(',')
    sim.BR[:] = BASE_BR + EXTRA[extra]; ai2.SLOT_W = float(slot)
    a = ai2.ai
    m = run(a, a, 60); v1 = run(a, sim.ai, 40); v2 = run(sim.ai, a, 40)
    print(f'{extra} slot {slot}: mirror {m}  vs-greedy new wins {v1[0].get("br",0)+v2[0].get("ge",0)}/80', flush=True)
