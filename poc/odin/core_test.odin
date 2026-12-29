package damas

import "core:testing"

@(test)
starting_board :: proc(t: ^testing.T) {
	b := initial()
	g := geometry()
	testing.expect(t,b[0] == .White_Pawn && b[31] == .Black_Pawn && b[12] == .Empty)
	for v in Variant {
		testing.expect(t,legal_moves(&g,b,.White,v).len == 7)
		testing.expect(t,evaluate(&g,b,.White,v) == 0)
	}
	for i in 0..<32 {
		r,c := coords(u8(i))
		testing.expect(t,square(r,c) == u8(i))
	}
	a := ascii(b)
	testing.expect(t,a[0] == 'w' && a[1] == ' ' && a[25] == '.' && a[57] == 'b')
}

@(test)
capacity_and_equality :: proc(t: ^testing.T) {
	moves: Move_List
	m := Move{from=9,to=18,count=1}
	m.captured[0] = 13
	for _ in 0..<257 { add(&moves,m) }
	copy := m
	copy.captured[11] = 22
	testing.expect(t,moves.len == 256 && same_move(moves.items[0],copy))
}

@(test)
capture_chain :: proc(t: ^testing.T) {
	g := geometry()
	b := forced_board()
	b[square(2,6)] = .White_Pawn
	legal := legal_moves(&g,b,.White,.English)
	testing.expect(t,legal.len == 1)
	m := legal.items[0]
	testing.expect(t,m.count == 2 && m.to == square(6,6))
	testing.expect(t,is_legal(&g,b,.White,.English,m) && !is_legal(&g,b,.Black,.English,m))
	child := apply_move(b,m)
	testing.expect(t,child[square(3,3)] == .Empty && child[square(5,5)] == .Empty && child[m.to] == .White_Pawn)
}

@(test)
promotion_and_forward :: proc(t: ^testing.T) {
	g := geometry()
	b: Board
	b[square(6,6)] = .White_Pawn
	legal := legal_moves(&g,b,.White,.English)
	testing.expect(t,legal.len == 2)
	testing.expect(t,apply_move(b,legal.items[0])[legal.items[0].to] == .White_King)
	b = {}
	b[square(3,3)] = .White_Pawn
	b[square(2,2)] = .Black_Pawn
	for v in Variant {
		moves := legal_moves(&g,b,.White,v)
		testing.expect(t,moves.len == 2)
		for m in moves.items[:moves.len] {
			row,_ := coords(m.to)
			testing.expect(t,m.count == 0 && row == 4)
		}
	}
}

@(test)
spanish_flying_and_quantity :: proc(t: ^testing.T) {
	g := geometry()
	b: Board
	b[square(4,4)] = .White_King
	testing.expect(t,legal_moves(&g,b,.White,.Spanish).len == 13)
	b = {}
	b[square(1,1)] = .White_King
	b[square(3,3)] = .Black_Pawn
	legal := legal_moves(&g,b,.White,.Spanish)
	testing.expect(t,legal.len == 4)
	for m in legal.items[:legal.len] { testing.expect(t,m.count == 1 && m.captured[0] == square(3,3)) }
	b = forced_board()
	b[square(4,0)] = .White_Pawn
	b[square(5,1)] = .Black_Pawn
	longest := legal_moves(&g,b,.White,.Spanish)
	testing.expect(t,longest.len == 1 && longest.items[0].count == 2)
}

@(test)
spanish_quality :: proc(t: ^testing.T) {
	g := geometry()
	b: Board
	b[square(2,2)] = .White_Pawn
	b[square(3,3)] = .Black_King
	b[square(2,6)] = .White_Pawn
	b[square(3,5)] = .Black_Pawn
	moves := legal_moves(&g,b,.White,.Spanish)
	testing.expect(t,moves.len == 1 && moves.items[0].from == square(2,2))
}

@(test)
generated_position_hashes :: proc(t: ^testing.T) {
	g := geometry()
	keys := make_keys()
	seed := u64(42)
	for v in Variant {
		b,turn := initial(),Color.White
		checked := 0
		for _ in 0..<160 {
			legal := legal_moves(&g,b,turn,v)
			if legal.len == 0 {
				b,turn = initial(),.White
				continue
			}
			m := legal.items[splitmix(&seed)%u64(legal.len)]
			testing.expect(t,is_legal(&g,b,turn,v,m))
			next := apply_move(b,m)
			testing.expect(t,update_hash(&keys,b,m,next,hash(&keys,b,turn)) == hash(&keys,next,opposite(turn)))
			b,turn = next,opposite(turn)
			checked += 1
		}
		testing.expect(t,checked >= 100)
	}
}

@(test)
evaluation_scores :: proc(t: ^testing.T) {
	g := geometry()
	b: Board
	b[square(2,2)] = .White_Pawn
	b[square(4,4)] = .White_Pawn
	b[square(6,6)] = .Black_Pawn
	testing.expect(t,evaluate(&g,b,.White,.English) == 152 && evaluate(&g,b,.Black,.English) == -152)
	b = {}
	b[square(6,6)] = .White_Pawn
	testing.expect(t,evaluate(&g,b,.White,.English) == 202)
	b = {}
	b[square(4,4)] = .White_King
	testing.expect(t,evaluate(&g,b,.White,.Spanish) == 544)
}

@(test)
repetition_history :: proc(t: ^testing.T) {
	b: Board
	b[square(4,2)] = .White_King
	b[square(4,6)] = .Black_King
	b[square(6,6)] = .Black_Pawn
	child := b
	child[square(4,2)] = .Empty
	child[square(3,1)] = .White_King
	keys := make_keys()
	history := make(map[u64]u8)
	defer delete(history)
	history[hash(&keys,child,.Black)] = 2
	r,ok := search(b,.White,3,.English,Search_State{history=history})
	testing.expect(t,ok && r.score == 0)
}

@(test)
no_moves_and_determinism :: proc(t: ^testing.T) {
	_,ok := search(Board{},.White,1,.English)
	testing.expect(t,!ok)
	a,ok1 := search(initial(),.White,3,.English)
	b,ok2 := search(initial(),.White,3,.English)
	testing.expect(t,ok1 && ok2 && same_move(a.chosen,b.chosen) && a.score == b.score && a.nodes == b.nodes)
}

@(test)
golden_and_workload :: proc(t: ^testing.T) {
	expected := [7][5]i64{
		{10,13,0,31,134}, {10,13,0,31,134}, {9,27,2,99999,1},
		{18,31,1,99997,13}, {27,30,0,99999,2}, {8,17,1,0,1}, {18,21,0,0,0},
	}
	for p,i in corpus() {
		r,ok := search(p.board,.White,p.depth,p.variant,Search_State{clock=p.clock})
		got := [5]i64{i64(r.chosen.from),i64(r.chosen.to),i64(r.chosen.count),i64(r.score),i64(r.nodes)}
		testing.expect(t,ok && got == expected[i])
	}
	testing.expect(t,benchmark(1) == 3573)
}
