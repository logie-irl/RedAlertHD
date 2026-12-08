import sim, ai2, sys, functools
from collections import Counter
for spec in sys.argv[1:]:
    risk, push, slot = map(float, spec.split(','))
    ai2.SLOT_W = slot
    a = functools.partial(ai2.ai, risk=risk, push=push)
    res=Counter(); t=[]; N=80
    for seed in range(N):
        g=sim.Game(seed)
        while not g.winner and g.turn<=80: g.apply(a(g))
        res[g.winner or 'draw']+=1; t.append(g.turn)
    t.sort(); print(spec, 'mirror', dict(res), 'median', t[N//2], 'p90', t[int(N*.9)], flush=True)
