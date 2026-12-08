import sim, ai2, sys
from collections import Counter
def match(br_ai, ge_ai, N=120, label=''):
    res = Counter(); turns=[]; st=Counter()
    for seed in range(N):
        g = sim.Game(seed)
        while not g.winner and g.turn <= 80:
            g.apply((br_ai if g.active == 'br' else ge_ai)(g))
        res[g.winner or 'draw'] += 1; turns.append(g.turn); st.update(g.stats)
    turns.sort()
    print(label, dict(res), 'median turns', turns[N//2], {k: round(v/N,1) for k,v in st.items() if k in ('close','kills','advances','fury','obj_taken')})
match(ai2.ai, ai2.ai, label='new vs new')
match(ai2.ai, sim.ai, label='new(BR) vs old(GE)')
match(sim.ai, ai2.ai, label='old(BR) vs new(GE)')
