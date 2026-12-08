package core

// Zobrist uses the same fixed-seed SplitMix64 stream as the Nim POC.
// The production Zig engine uses Xoshiro256, so cross-language *hashes*
// differ by design; semantic search results and incremental updates must agree.
type zobristKeys struct {
	Pieces [32][5]uint64
	Turn   uint64
}

func splitMix64(seed *uint64) uint64 {
	*seed += 0x9E3779B97F4A7C15
	x := *seed
	x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9
	x = (x ^ (x >> 27)) * 0x94D049BB133111EB
	return x ^ (x >> 31)
}

func makeKeys() (keys zobristKeys) {
	seed := uint64(0x9E3779B97F4A7C15)
	for sq := range keys.Pieces {
		for piece := range keys.Pieces[sq] {
			keys.Pieces[sq][piece] = splitMix64(&seed)
		}
	}
	keys.Turn = splitMix64(&seed)
	return
}

var zobrist = makeKeys()

// PositionHash returns a non-zero TT key (zero denotes an empty slot).
func PositionHash(board Board, turn Color) uint64 {
	var h uint64
	for sq, piece := range board {
		if piece != Empty {
			h ^= zobrist.Pieces[sq][piece]
		}
	}
	if turn == Black {
		h ^= zobrist.Turn
	}
	if h == 0 {
		return 1
	}
	return h
}

func UpdateHash(board Board, m Move, parentHash uint64) uint64 {
	h := parentHash ^ zobrist.Turn
	piece := board[m.From]
	h ^= zobrist.Pieces[m.From][piece]
	finalPiece := piece
	row := SquareToRowCol(m.To).Row
	if piece == WhitePawn && row == 7 {
		finalPiece = WhiteKing
	} else if piece == BlackPawn && row == 0 {
		finalPiece = BlackKing
	}
	h ^= zobrist.Pieces[m.To][finalPiece]
	for i := uint8(0); i < m.NumCaptured; i++ {
		sq := m.Captured[i]
		h ^= zobrist.Pieces[sq][board[sq]]
	}
	if h == 0 {
		return 1
	}
	return h
}
