import sim, ai2, sys
from collections import Counter
VARIANTS = {
 'mid3': [((1,4),None,False), ((5,4),None,False), ((10,5),None,False)],
 'mid2': [((5,4),None,False), ((5,6),None,False)],
 'ge-line': [((2,1),'br',False), ((6,1),'br',False), ((10,1),'br',False)],
}
def run(br_ai, ge_ai, N):
    res=Counter(); t=[]; obj=0
    for seed in range(N):
        g=sim.Game(seed)
        while not g.winner and g.turn<=80: g.apply((br_ai if g.active=='br' else ge_ai)(g))
        res[g.winner or 'draw']+=1; t.append(g.turn); obj += g.stats['obj_taken']
    t.sort(); return dict(res), t[N//2], obj/N
for v in sys.argv[1:]:
    sim.OBJ[:] = VARIANTS[v]
    m = run(ai2.ai, ai2.ai, 60); a = run(ai2.ai, sim.ai, 40); b = run(sim.ai, ai2.ai, 40)
    print(f'{v}: mirror {m[0]} median {m[1]} obj/game {m[2]:.1f} | planning beats greedy {a[0].get("br",0)+b[0].get("ge",0)}/80', flush=True)
