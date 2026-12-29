package damas

Keys :: struct { pieces: [32][5]u64, turn: u64 }

splitmix :: proc(seed: ^u64) -> u64 {
	seed^ += 0x9E3779B97F4A7C15
	x := seed^
	x = (x ~ (x >> 30)) * 0xBF58476D1CE4E5B9
	x = (x ~ (x >> 27)) * 0x94D049BB133111EB
	return x ~ (x >> 31)
}

make_keys :: proc() -> Keys {
	seed := u64(0x9E3779B97F4A7C15)
	keys: Keys
	for &row in keys.pieces {
		for &p in row { p = splitmix(&seed) }
	}
	keys.turn = splitmix(&seed)
	return keys
}

hash :: proc(keys: ^Keys, b: Board, turn: Color) -> u64 {
	h: u64 = 0 if turn == .White else keys.turn
	for p,sq in b { if p != .Empty { h ~= keys.pieces[sq][int(p)] } }
	return 1 if h == 0 else h
}

update_hash :: proc(keys: ^Keys, b: Board, m: Move, child: Board, parent: u64) -> u64 {
	h := parent ~ keys.turn ~ keys.pieces[m.from][int(b[m.from])] ~ keys.pieces[m.to][int(child[m.to])]
	for i in 0..<m.count {
		sq := m.captured[i]
		h ~= keys.pieces[sq][int(b[sq])]
	}
	return 1 if h == 0 else h
}

MATE :: i32(100_000)
INF :: i32(2_147_483_647)
MAX_DEPTH :: u8(24)
TT_SIZE :: 1 << 16

Bound :: enum u8 { Exact, Lower, Upper }

Entry :: struct {
	key: u64,
	depth: u8,
	score: i32,
	bound: Bound,
	m: Move,
}

Search_State :: struct {
	clock: u16,
	history: map[u64]u8,
}

Search_Result :: struct {
	chosen: Move,
	score: i32,
	depth: u8,
	nodes: u64,
}

Context :: struct {
	g: ^Geometry,
	keys: ^Keys,
	variant: Variant,
	table: []Entry,
	path: [26]u64,
	history: map[u64]u8,
	nodes: u64,
}

Node :: struct {
	depth,ply: u8,
	clock: u16,
	base: u8,
	key: u64,
}

priority :: proc(m: Move, b: Board, hint: Maybe(Move)) -> i32 {
	if h,ok := hint.?; ok && h.from == m.from && h.to == m.to && h.count == m.count { return 1_000_000 }
	if m.count == 0 { return 0 }
	victim: i32 = 300 if king(b[m.captured[0]]) else 100
	attacker: i32 = 300 if king(b[m.from]) else 100
	return 10 * victim - attacker
}

order :: proc(moves: ^Move_List, b: Board, hint: Maybe(Move)) {
	for i in 1..<moves.len {
		m := moves.items[i]
		p := priority(m,b,hint)
		j := i
		for j > 0 && priority(moves.items[j-1],b,hint) < p {
			moves.items[j] = moves.items[j-1]
			j -= 1
		}
		moves.items[j] = m
	}
}

tt_score :: proc(score: i32, ply: u8, storing: bool) -> i32 {
	offset := i32(ply) if storing else -i32(ply)
	if score >= MATE - 1024 { return score + offset }
	if score <= -MATE + 1024 { return score - offset }
	return score
}

repeat_count :: proc(ctx: ^Context, key: u64, node: Node) -> u64 {
	count := u64(ctx.history[key])
	for i in node.base..<node.ply+1 { if ctx.path[i] == key { count += 1 } }
	return count
}

child_score :: proc(ctx: ^Context, b: Board, turn: Color, m: Move, node: Node, alpha,beta: i32) -> i32 {
	child := apply_move(b,m)
	key := update_hash(ctx.keys,b,m,child,node.key)
	irreversible := m.count > 0 || (king(child[m.to]) && !king(b[m.from]))
	clock := u16(0) if irreversible else u16(min(u32(node.clock)+1,65535))
	if clock >= 80 || (!irreversible && repeat_count(ctx,key,node) >= 2) { return 0 }
	ply := node.ply + 1
	ctx.path[ply] = key
	base := ply if irreversible else node.base
	return -negamax(ctx,child,opposite(turn),Node{depth=node.depth-1,ply=ply,clock=clock,base=base,key=key},-beta,-alpha)
}

negamax :: proc(ctx: ^Context, b: Board, turn: Color, node: Node, alpha_input,beta_input: i32) -> i32 {
	ctx.nodes += 1
	legal := legal_moves(ctx.g,b,turn,ctx.variant)
	if legal.len == 0 {
		for p in b { if belongs(p,turn) { return 0 } }
		return -MATE + i32(node.ply)
	}
	if node.depth == 0 { return evaluate(ctx.g,b,turn,ctx.variant) }
	alpha,beta := alpha_input,beta_input
	slot := node.key & (TT_SIZE-1)
	cached := ctx.table[slot]
	hit := cached.key == node.key
	if hit && cached.depth >= node.depth {
		score := tt_score(cached.score,node.ply,false)
		switch cached.bound {
		case .Exact: return score
		case .Lower: alpha = max(alpha,score)
		case .Upper: beta = min(beta,score)
		}
		if alpha >= beta { return score }
	}
	hint: Maybe(Move) = cached.m if hit else nil
	order(&legal,b,hint)
	best := -INF
	chosen: Move
	for m in legal.items[:legal.len] {
		score := child_score(ctx,b,turn,m,node,alpha,beta)
		if score > best { best,chosen = score,m }
		alpha = max(alpha,score)
		if alpha >= beta { break }
	}
	bound := Bound.Lower if alpha >= beta else (Bound.Exact if best > alpha_input else Bound.Upper)
	if ctx.table[slot].key == 0 || node.depth >= ctx.table[slot].depth {
		ctx.table[slot] = Entry{key=node.key,depth=node.depth,score=tt_score(best,node.ply,true),bound=bound,m=chosen}
	}
	return best
}

search :: proc(b: Board, turn: Color, depth_input: u8, variant: Variant, state: Search_State = {}) -> (Search_Result,bool) {
	g := geometry()
	keys := make_keys()
	depth := clamp(depth_input,1,MAX_DEPTH)
	legal := legal_moves(&g,b,turn,variant)
	if legal.len == 0 { return {},false }
	table := make([]Entry,TT_SIZE)
	defer delete(table)
	ctx := Context{g=&g,keys=&keys,variant=variant,table=table,history=state.history}
	node := Node{depth=depth,clock=state.clock,base=1,key=hash(&keys,b,turn)}
	best,chosen := -INF,legal.items[0]
	for m in legal.items[:legal.len] {
		score := child_score(&ctx,b,turn,m,node,best,INF)
		if score > best { best,chosen = score,m }
	}
	return Search_Result{chosen=chosen,score=best,depth=depth,nodes=ctx.nodes},true
}
