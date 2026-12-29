package damas

import "core:fmt"
import "core:os"
import "core:strconv"

Position :: struct {
	name: string,
	board: Board,
	variant: Variant,
	depth: u8,
	clock: u16,
}

forced_board :: proc() -> Board {
	b: Board
	b[square(2,2)] = .White_Pawn
	b[square(3,3)] = .Black_Pawn
	b[square(5,5)] = .Black_Pawn
	return b
}

flying_board :: proc() -> Board {
	b: Board
	b[square(4,4)] = .White_King
	b[square(6,6)] = .Black_Pawn
	b[square(0,0)] = .Black_King
	return b
}

corpus :: proc() -> [7]Position {
	promotion,stalemate,clock: Board
	promotion[square(6,6)] = .White_Pawn
	stalemate[square(2,0)] = .White_Pawn
	stalemate[square(0,0)] = .Black_King
	stalemate[square(1,1)] = .Black_Pawn
	stalemate[square(0,2)] = .Black_Pawn
	stalemate[square(3,1)] = .Black_Pawn
	clock[square(4,4)] = .White_Pawn
	clock[square(5,5)] = .White_Pawn
	clock[square(1,1)] = .Black_Pawn
	return {
		{"opening-english",initial(),.English,3,0},
		{"opening-spanish",initial(),.Spanish,3,0},
		{"forced-capture",forced_board(),.English,3,0},
		{"flying-king",flying_board(),.Spanish,3,0},
		{"promotion",promotion,.English,2,0},
		{"stalemate",stalemate,.English,3,0},
		{"draw-clock",clock,.English,3,79},
	}
}

benchmark :: proc(rounds: int) -> u64 {
	total: u64
	b,f := initial(),flying_board()
	for _ in 0..<rounds {
		a,ok1 := search(b,.White,5,.English)
		c,ok2 := search(b,.White,5,.Spanish)
		d,ok3 := search(f,.White,5,.Spanish)
		assert(ok1 && ok2 && ok3)
		total += a.nodes + c.nodes + d.nodes
	}
	return total
}

main :: proc() {
	if len(os.args) > 1 && os.args[1] == "--bench" {
		rounds := 30
		if len(os.args) > 2 {
			n,ok := strconv.parse_int(os.args[2])
			if !ok || n < 1 || n > 10000 { os.exit(1) }
			rounds = n
		}
		fmt.printf("BENCH:%d\n",benchmark(rounds))
		return
	}
	for p in corpus() {
		r,ok := search(p.board,.White,p.depth,p.variant,Search_State{clock=p.clock})
		if !ok { os.exit(1) }
		fmt.printf("%s:%d:%d:%d:%d:%d\n",p.name,r.chosen.from,r.chosen.to,r.chosen.count,r.score,r.nodes)
	}
}
