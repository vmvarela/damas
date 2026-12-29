package damas

Color :: enum u8 { White, Black }
Variant :: enum u8 { English, Spanish }
Piece :: enum u8 { Empty, White_Pawn, White_King, Black_Pawn, Black_King }
Board :: [32]Piece

Move :: struct {
	from, to: u8,
	captured: [12]u8,
	count: u8,
}

Move_List :: struct {
	items: [256]Move,
	len: int,
}

Geometry :: [32][4][7]u8
OFF :: u8(32)
DIRS :: [4][2]i8{{-1, -1}, {-1, 1}, {1, -1}, {1, 1}}

square :: proc(row, col: u8) -> u8 { return row * 4 + col / 2 }

coords :: proc(sq: u8) -> (row, col: u8) {
	row = sq / 4
	col = sq % 4 * 2 + row % 2
	return
}

initial :: proc() -> Board {
	b: Board
	for i in 0..<12 { b[i] = .White_Pawn }
	for i in 20..<32 { b[i] = .Black_Pawn }
	return b
}

opposite :: proc(turn: Color) -> Color {
	return .Black if turn == .White else .White
}

belongs :: proc(piece: Piece, turn: Color) -> bool {
	if turn == .White { return piece == .White_Pawn || piece == .White_King }
	return piece == .Black_Pawn || piece == .Black_King
}

king :: proc(piece: Piece) -> bool { return piece == .White_King || piece == .Black_King }

ascii :: proc(board: Board) -> [64]u8 {
	out: [64]u8
	chars := ".wWbB"
	for &c in out { c = ' ' }
	for p, sq in board {
		r,c := coords(u8(sq))
		out[r * 8 + c] = chars[int(p)]
	}
	return out
}

geometry :: proc() -> Geometry {
	g: Geometry
	for sq in 0..<32 {
		r,c := coords(u8(sq))
		for dir,d in DIRS {
			row,col := i8(r),i8(c)
			for i in 0..<7 {
				row += dir[0]
				col += dir[1]
				g[sq][d][i] = OFF
				if 0 <= row && row < 8 && 0 <= col && col < 8 {
					g[sq][d][i] = square(u8(row),u8(col))
				}
			}
		}
	}
	return g
}

first_dir :: proc(p: Piece) -> int { return 2 if p == .White_Pawn else 0 }
end_dir :: proc(p: Piece) -> int { return 2 if p == .Black_Pawn else 4 }

same_move :: proc(a,b: Move) -> bool {
	if a.from != b.from || a.to != b.to || a.count != b.count { return false }
	for i in 0..<a.count { if a.captured[i] != b.captured[i] { return false } }
	return true
}

add :: proc(list: ^Move_List, m: Move) {
	if list.len < len(list.items) {
		list.items[list.len] = m
		list.len += 1
	}
}

promoted :: proc(piece: Piece, target: u8) -> Piece {
	if piece == .White_Pawn && target / 4 == 7 { return .White_King }
	if piece == .Black_Pawn && target / 4 == 0 { return .Black_King }
	return piece
}

apply_move :: proc(board: Board, m: Move) -> Board {
	b := board
	b[m.from] = .Empty
	b[m.to] = promoted(board[m.from],m.to)
	for i in 0..<m.count { b[m.captured[i]] = .Empty }
	return b
}

captures :: proc(g: ^Geometry, b: Board, turn: Color, variant: Variant, m: Move, visited: u32, out: ^Move_List) {
	piece := b[m.from]
	if m.count > 0 && promoted(piece,m.to) != piece {
		add(out,m)
		return
	}
	made := false
	flying := variant == .Spanish && king(piece)
	for d in first_dir(piece)..<end_dir(piece) {
		ray := g[m.to][d]
		n := 0
		if flying {
			for n < len(ray) {
				sq := ray[n]
				if sq == OFF || (sq != m.from && b[sq] != .Empty) { break }
				n += 1
			}
		}
		if n >= 6 { continue }
		enemy := ray[n]
		if enemy == OFF || !belongs(b[enemy],opposite(turn)) { continue }
		for i in n+1..<len(ray) {
			target := ray[i]
			if target == OFF || b[target] != .Empty { break }
			bit := u32(1) << target
			if visited & bit == 0 {
				child := b
				child[enemy] = .Empty
				chain := m
				chain.to = target
				chain.captured[m.count] = enemy
				chain.count += 1
				captures(g,child,turn,variant,chain,visited | bit,out)
				made = true
			}
			if !flying { break }
		}
	}
	if !made && m.count > 0 { add(out,m) }
}

capture_priority :: proc(b: Board, m: Move) -> int {
	quality := 0
	for i in 0..<m.count { if king(b[m.captured[i]]) { quality += 1 } }
	return int(m.count) * 16 + quality
}

filter_captures :: proc(b: Board, moves: ^Move_List) {
	best := 0
	for m in moves.items[:moves.len] { best = max(best,capture_priority(b,m)) }
	unique := 0
	for m in moves.items[:moves.len] {
		if capture_priority(b,m) != best { continue }
		duplicate := false
		for old in moves.items[:unique] {
			if same_move(old,m) { duplicate = true; break }
		}
		if !duplicate {
			moves.items[unique] = m
			unique += 1
		}
	}
	moves.len = unique
}

legal_moves :: proc(g: ^Geometry, b: Board, turn: Color, variant: Variant) -> Move_List {
	moves: Move_List
	for piece, i in b {
		sq := u8(i)
		if belongs(piece,turn) { captures(g,b,turn,variant,Move{from=sq,to=sq},u32(1)<<sq,&moves) }
	}
	if variant == .Spanish { filter_captures(b,&moves) }
	if moves.len > 0 { return moves }
	for piece,i in b {
		if !belongs(piece,turn) { continue }
		flying := variant == .Spanish && king(piece)
		for d in first_dir(piece)..<end_dir(piece) {
			for to in g[i][d] {
				if to == OFF || b[to] != .Empty { break }
				add(&moves,Move{from=u8(i),to=to})
				if !flying { break }
			}
		}
	}
	return moves
}

is_legal :: proc(g: ^Geometry, b: Board, turn: Color, variant: Variant, m: Move) -> bool {
	legal := legal_moves(g,b,turn,variant)
	for candidate in legal.items[:legal.len] {
		if same_move(candidate,m) { return true }
	}
	return false
}

destinations :: proc(g: ^Geometry, b: Board, sq: u8, variant: Variant) -> i32 {
	piece := b[sq]
	flying := variant == .Spanish && king(piece)
	count: i32
	for d in first_dir(piece)..<end_dir(piece) {
		for to in g[sq][d] {
			if to == OFF || b[to] != .Empty { break }
			count += 1
			if !flying { break }
		}
	}
	return count
}

evaluate :: proc(g: ^Geometry, b: Board, turn: Color, variant: Variant) -> i32 {
	score: i32
	for piece,i in b {
		if piece == .Empty { continue }
		sq := u8(i)
		white := belongs(piece,.White)
		r,c := coords(sq)
		mobility := destinations(g,b,sq,variant)
		value: i32
		if king(piece) {
			value = 300 if variant == .English else 500
			if c == 3 || c == 4 { value += 5 }
			value += 3 * mobility
		} else {
			advance := i32(r) if white else 7 - i32(r)
			value = 100 + 10 * advance + mobility
			if advance == 6 && mobility > 0 { value += 40 }
			if c == 0 || c == 7 {
				value -= 10
				can_capture := false
				other := Color.Black if white else Color.White
				for d in first_dir(piece)..<end_dir(piece) {
					mid,to := g[sq][d][0],g[sq][d][1]
					if mid != OFF && to != OFF && belongs(b[mid],other) && b[to] == .Empty { can_capture = true }
				}
				if mobility == 0 && !can_capture { value -= 50 }
			}
		}
		score += value if belongs(piece,turn) else -value
	}
	return score
}
