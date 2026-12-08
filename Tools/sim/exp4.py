import sim, ai2, sys
from collections import Counter
def match(br, ge, N=80):
    res=Counter(); t=[]
    for seed in range(N):
        g=sim.Game(seed)
        while not g.winner and g.turn<=80: g.apply((br if g.active=='br' else ge)(g))
        res[g.winner or 'draw']+=1; t.append(g.turn)
    t.sort(); return dict(res), t[N//2]
for w in [float(x) for x in sys.argv[1:]]:
    ai2.SLOT_W = w
    print('slot weight', w, 'new(BR) vs old', match(ai2.ai, sim.ai), 'old vs new(GE)', match(sim.ai, ai2.ai))
