"""Python mirror of GameCore (engine + SimpleAI) for AI-vs-AI simulation. Keep in sync with Swift."""
import random, itertools, sys
from collections import Counter

W, H = 12, 11
ROWS = ["..f..hh..b..", "tttt..tt.ttt", ".o..w..o.w..", "..ww.oo.ww..", ".o...r...o.f", "f..o..oo..o.",
        "..o..r..o...", "..ww.o..ww.o", ".w..o..w..o.", "ttt.ttt..ttt", "..b..ff..h.."]
# stop, attackerPenalty, ignS ranged, ignS close, ignF ranged, ignF close, blocksLOS
T = {'.': (0,0,0,0,0,0,0), 't': (0,0,2,1,2,1,0), 'c': (0,0,2,1,2,1,0), 'w': (1,1,0,0,0,0,0), 'o': (0,0,1,1,1,1,0),
     'f': (1,1,1,1,0,0,1), 'h': (0,0,1,1,0,0,0), 'b': (1,1,1,1,1,1,1), 'r': (1,0,1,1,1,1,1), 'k': (1,0,2,2,2,2,0),
     '=': (0,0,0,0,0,0,0)}
KINDS = {
    'inf': dict(strength=4, move=2, move_fire=1, range=4, dice=[3, 2, 1, 1], los=True, gain=True),
    'mg':  dict(strength=4, move=1, move_fire=0, range=5, dice=[3, 3, 3, 1, 1], los=True, gain=False),
    'mor': dict(strength=4, move=1, move_fire=0, range=6, dice=[3, 2, 2, 2, 1, 1], los=False, gain=False),
}
INF = KINDS['inf']
def K(u): return KINDS[u['kind']]
BR = [(0,9,'inf'),(2,9,'inf'),(4,9,'inf'),(5,9,'inf'),(6,9,'inf'),(9,9,'mg'),(10,9,'inf'),(11,9,'inf'),(5,10,'mor')]
GE = [(0,1,'inf'),(2,1,'inf'),(3,1,'mg'),(6,1,'inf'),(7,1,'inf'),(9,1,'inf'),(10,1,'inf'),(11,1,'inf'),(6,0,'mor')]
OBJ = [((1,4),None,False), ((5,4),None,False), ((10,5),None,False)]  # (hex, side or None = either, permanent) — mirrors Scenarios.demo
FACES = ['soldier','soldier','burst','hq','flag','deadly']

def terr(c): return ROWS[c[1]][c[0]] if inmap(c) else '.'
def inmap(c): return 0 <= c[0] < W and 0 <= c[1] < H
def cube(c):
    x = c[0] - (c[1] - (c[1] & 1)) // 2; z = c[1]; return (x, -x - z, z)
def dist(a, b):
    A, B = cube(a), cube(b); return max(abs(A[i] - B[i]) for i in range(3))
def nbrs(c):
    e = [(1,0),(0,-1),(-1,-1),(-1,0),(-1,1),(0,1)]; o = [(1,0),(1,-1),(0,-1),(-1,0),(0,1),(1,1)]
    return [(c[0]+d[0], c[1]+d[1]) for d in (e if c[1] % 2 == 0 else o)]
def xpos(c): return c[0] + (0.5 if c[1] & 1 else 0)
def swround(v):  # Swift .rounded() = half away from zero
    import math; return math.floor(v + 0.5) if v >= 0 else -math.floor(-v + 0.5)
def rnd(x, y, z):
    rx, ry, rz = swround(x), swround(y), swround(z)
    dx, dy, dz = abs(rx-x), abs(ry-y), abs(rz-z)
    if dx > dy and dx > dz: rx = -ry - rz
    elif dy > dz: ry = -rx - rz
    else: rz = -rx - ry
    rx, rz = int(rx), int(rz); return (rx + (rz - (rz & 1)) // 2, rz)
def line(a, b):
    n = dist(a, b)
    if n == 0: return [a]
    A, B = cube(a), cube(b)
    return [rnd(A[0]+(B[0]-A[0])*i/n+1e-6, A[1]+(B[1]-A[1])*i/n+1e-6, A[2]+(B[2]-A[2])*i/n-2e-6) for i in range(n+1)]
def sector_ok(sec, col, side='br'):
    if side == 'ge': col = W - 1 - col   # top player's left = bottom player's right
    third = W // 3
    return {'left': col <= third, 'centre': third-1 <= col <= 2*third, 'right': col >= 2*third-1}[sec]

def deck():  # (sectors, count, perSector) — mirrors CardLibrary.json
    d = []
    for c, copies in ((1, (2,4,2)), (2, (4,5,4)), (3, (3,4,3)), (99, (2,1,2))):
        for s, n in zip(['left','centre','right'], copies): d += [([s], c, False)] * n
    d += [(['left','centre','right'], 1, True)] * 2 + [(['left','centre','right'], 2, True)] + [(['left','right'], 2, True)]
    return d

def score(faces, close, iS, iF):
    sol = faces.count('soldier')
    hits = max(0, sol - iS) + faces.count('burst') + (faces.count('deadly') if close else 0)
    return hits, max(0, faces.count('flag') - iF), faces.count('hq')

ODDS = {}
def odds(n, close, iS, iF, strength):
    k = (n, close, iS, iF, strength)
    if k not in ODDS:
        tot = sh = fl = ki = 0
        for r in itertools.product(FACES, repeat=n):
            h, f, _ = score(list(r), close, iS, iF); tot += 1; sh += h
            if h >= strength: ki += 1
            elif f > 0: fl += 1
        ODDS[k] = (sh/tot, fl/tot, ki/tot)
    return ODDS[k]

class Game:
    def __init__(s, seed, medals=5):
        s.rng = random.Random(seed)
        s.units = {}
        i = 1
        for side, pos in (('br', BR), ('ge', GE)):
            for p in pos: s.units[i] = dict(id=i, side=side, pos=(p[0], p[1]), kind=(p[2] if len(p) > 2 else 'inf'), str=4); i += 1
        s.deck, s.hand, s.disc = {}, {}, {}
        for side in ('br','ge'):
            d = deck(); s.rng.shuffle(d); s.hand[side] = d[:4]; s.deck[side] = d[4:]; s.disc[side] = []
        s.active = 'br'; s.turn = 1; s.phase = 'card'; s.card = None
        s.ordered, s.moved, s.attacked, s.osec = set(), {}, set(), {}
        s.pending, s.fury = None, set()
        s.medals = {'br': 0, 'ge': 0}; s.hq = {'br': 2, 'ge': 2}; s.winner = None; s.medals_to_win = medals
        s.stats = Counter(); s.obj_holder = {}
    def at(s, c):
        for u in s.units.values():
            if u['pos'] == c: return u
    def can_act(s, u):
        if s.winner or s.phase != 'act' or u['side'] != s.active: return False
        if u['id'] in s.ordered: return True
        return s.slot(u) is not None
    def slot(s, u):
        secs, cnt, per = s.card
        mine = [x for x in secs if sector_ok(x, u['pos'][0], u['side'])]
        if per: return next((x for x in mine if list(s.osec.values()).count(x) < cnt), None)
        return mine[0] if mine and len(s.ordered) < cnt else None
    def order(s, uid):
        if uid in s.ordered: return
        sl = s.slot(s.units[uid])
        if sl: s.osec[uid] = sl
        s.ordered.add(uid)
    def moves(s, uid):
        u = s.units.get(uid)
        if not u or not s.can_act(u) or uid in s.moved or s.attacked: return {}
        best, fr = {}, [(u['pos'], 0)]
        while fr:
            p, c = fr.pop(0)
            if p != u['pos'] and T[terr(p)][0]: continue
            for n in nbrs(p):
                if not inmap(n) or s.at(n): continue
                nc = c + 1
                if nc > K(u)['move'] or (n in best and best[n] <= nc): continue
                best[n] = nc; fr.append((n, nc))
        return best
    def los(s, a, b):
        for h in line(a, b)[1:-1]:
            if T[terr(h)][6] or s.at(h): return False
        return True
    def preview(s, u, t):
        r = dist(u['pos'], t['pos'])
        if t['side'] == u['side'] or r < 1 or r > K(u)['range']: return None
        if r > 1 and K(u)['los'] and not s.los(u['pos'], t['pos']): return None
        close = r == 1
        pen = T[terr(u['pos'])][1] if s.moved.get(u['id'], 0) > 0 else 0
        n = K(u)['dice'][r-1] - pen
        if n <= 0: return None
        tt = T[terr(t['pos'])]
        iS = tt[3] if close else tt[2]; iF = tt[5] if close else tt[4]
        if close and terr(t['pos']) == 'h' and terr(u['pos']) == 'h': iS = 0
        eh, rc, ec = odds(n, close, iS, iF, t['str'])
        return dict(a=u['id'], t=t['id'], tpos=t['pos'], n=n, close=close, iS=iS, iF=iF, eh=eh, rc=rc, ec=ec)
    def adj_enemies(s, u): return [t for t in s.units.values() if t['side'] != u['side'] and dist(t['pos'], u['pos']) == 1]
    def attacks(s, uid):
        u = s.units.get(uid)
        if not u or s.pending or not s.can_act(u): return []
        fury = uid in s.fury
        if not fury and (uid in s.attacked or s.moved.get(uid, 0) > K(u)['move_fire']): return []
        adj = s.adj_enemies(u)
        cands = adj if (adj or fury) else [t for t in s.units.values() if t['side'] != u['side']]
        return [p for p in (s.preview(u, t) for t in cands) if p]
    def apply(s, cmd):
        assert not s.winner
        k = cmd[0]
        if s.pending and k not in ('advance', 'hold'): s.pending = None
        if k == 'advance':
            uid, to, f = s.pending; assert uid == cmd[1] and not s.at(to)
            s.units[uid]['pos'] = to; s.pending = None; s.stats['advances'] += 1
            if f: s.fury.add(uid)
        elif k == 'hold':
            s.pending = None
        elif k == 'card':
            assert s.phase == 'card'; s.card = s.hand[s.active].pop(cmd[1]); s.phase = 'act'
        elif k == 'move':
            uid, to = cmd[1], cmd[2]; m = s.moves(uid); assert to in m, cmd
            assert not s.attacked; s.order(uid); s.units[uid]['pos'] = to; s.moved[uid] = m[to]; s.stats['moves'] += 1
        elif k == 'attack':
            p = cmd[1]; a = p['a']; was_fury = a in s.attacked and a in s.fury
            if was_fury: s.stats['fury'] += 1
            s.order(a); s.attacked.add(a); s.fury.discard(a); s.resolve(p)
            u = s.units.get(a)
            if (p['close'] and not s.winner and u and K(u)['gain'] and not s.at(p['tpos'])
                    and not (s.moved.get(a, 0) > 0 and T[terr(u['pos'])][0])):
                s.pending = (a, p['tpos'], not was_fury)
        elif k == 'end':
            assert s.phase == 'act'; s.end_turn()
        if not s.winner: s.update_objectives()
    def update_objectives(s):
        for i, (h, side, perm) in enumerate(OBJ):
            occ = s.at(h); holder = s.obj_holder.get(i)
            want = occ['side'] if (occ and (side is None or occ['side'] == side)) else None
            if holder == want or (perm and holder): continue
            if holder: s.medals[holder] -= 1
            if want: s.medals[want] += 1; s.stats['obj_taken'] += 1
            s.obj_holder[i] = want
        for sd in (s.active, 'ge' if s.active == 'br' else 'br'):
            if not s.winner and s.medals[sd] >= s.medals_to_win: s.winner = sd
    def inflict(s, tid, hits):
        t = s.units[tid]; t['str'] -= hits; s.stats['hits'] += hits
        if t['str'] > 0: return False
        del s.units[tid]; s.medals[s.active] += 1; s.stats['kills'] += 1
        if s.medals[s.active] >= s.medals_to_win or not any(u['side'] != s.active for u in s.units.values()):
            s.winner = s.active
        return True
    def resolve(s, p):
        faces = [FACES[s.rng.randrange(6)] for _ in range(p['n'])]
        h, f, hq = score(faces, p['close'], p['iS'], p['iF'])
        s.hq[s.active] += hq; s.stats['close' if p['close'] else 'ranged'] += 1
        if h and s.inflict(p['t'], h): return
        for _ in range(f):
            t = s.units.get(p['t'])
            if not t: return
            step = 1 if t['side'] == 'br' else -1
            opts = [n for n in nbrs(t['pos']) if n[1] - t['pos'][1] == step and inmap(n) and not s.at(n)]
            if opts:
                t['pos'] = max(opts, key=lambda n: (T[terr(n)][2], -n[0])); s.stats['retreats'] += 1
            else:
                s.stats['blocked'] += 1
                if s.inflict(t['id'], 1): return
    def end_turn(s):
        side = s.active; s.disc[side].append(s.card); s.card = None
        s.ordered, s.moved, s.attacked, s.osec = set(), {}, set(), {}
        s.pending, s.fury = None, set()
        while len(s.hand[side]) < 4:
            if not s.deck[side]:
                s.deck[side] = s.disc[side]; s.disc[side] = []; s.rng.shuffle(s.deck[side])
                if not s.deck[side]: break
            s.hand[side].append(s.deck[side].pop(0))
        s.active = 'ge' if side == 'br' else 'br'
        if s.active == 'br': s.turn += 1
        s.phase = 'card'

def pos_score(g, h, enemies):
    d = min(dist(e['pos'], h) for e in enemies)
    return (d - 2 if d >= 2 else 1.5) - T[terr(h)][2] * 0.6

def ai(g):
    me = g.active; enemies = [u for u in g.units.values() if u['side'] != me]
    if g.pending: return ('advance', g.pending[0])
    if g.phase == 'card':
        def cs(c):
            mine = [u for u in g.units.values() if u['side'] == me and any(sector_ok(x, u['pos'][0], me) for x in c[0])]
            eng = [u for u in mine if any(dist(e['pos'], u['pos']) <= 4 for e in enemies)]
            tot = c[1] * len(c[0]) if c[2] else c[1]
            return min(tot, len(eng)) + 0.3 * min(tot, len(mine))
        hand = g.hand[me]; best = max(range(len(hand)), key=lambda i: cs(hand[i]))
        return ('card', best)
    best = None
    for u in [u for u in g.units.values() if u['side'] == me]:
        for p in g.attacks(u['id']):
            v = p['eh'] + p['rc'] * 0.3 + p['ec'] * 2.0
            if v > 0.15 and (not best or v > best[1]): best = (p, v)
    if best: return ('attack', best[0])
    bm = None
    for u in [u for u in g.units.values() if u['side'] == me]:
        if g.attacked: break
        m = g.moves(u['id'])
        if not m: continue
        cur = pos_score(g, u['pos'], enemies)
        for h in m:
            gain = cur - pos_score(g, h, enemies)
            if gain > 0.25 and (not bm or gain > bm[2]): bm = (u['id'], h, gain)
    if bm: return ('move', bm[0], bm[1])
    return ('end',)

def play(seed, max_turns=80):
    g = Game(seed)
    steps = 0
    while not g.winner and g.turn <= max_turns:
        g.apply(ai(g)); steps += 1
    return g

if __name__ == '__main__':
    N = int(sys.argv[1]) if len(sys.argv) > 1 else 300
    res = Counter(); turns = []; tot = Counter(); hq = []
    for seed in range(N):
        g = play(seed)
        res[g.winner or 'draw'] += 1; turns.append(g.turn); tot.update(g.stats); hq.append(g.hq['br'] + g.hq['ge'])
    turns.sort()
    print('results', dict(res))
    print('turns median', turns[len(turns)//2], 'min', turns[0], 'max', turns[-1])
    print('per game', {k: round(v / N, 1) for k, v in tot.items()})
    print('HQ tokens accumulated per game (both sides)', sum(hq) / N)
