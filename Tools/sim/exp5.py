import sim, ai2, sys, functools
from collections import Counter
def match(br, ge, N=60):
    res=Counter(); t=[]
    for seed in range(N):
        g=sim.Game(seed)
        while not g.winner and g.turn<=80: g.apply((br if g.active=='br' else ge)(g))
        res[g.winner or 'draw']+=1; t.append(g.turn)
    t.sort(); return res, t[N//2]
for spec in sys.argv[1:]:
    risk, push, slot = map(float, spec.split(','))
    ai2.SLOT_W = slot
    a = functools.partial(ai2.ai, risk=risk, push=push)
    r1, t1 = match(a, sim.ai); r2, t2 = match(sim.ai, a)
    print(f'risk {risk} push {push} slot {slot}: new wins {r1["br"]+r2["ge"]}/120  (turns {t1},{t2})', flush=True)
