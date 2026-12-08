package core

// Positional evaluator ported from Zig's minimax.zig, with exact-value
// regression tests for material, mobility, promotion and edge structure.
type rayTable [32][4][7]int8

func makeRays() (rays rayTable) {
	for sq := range rays {
		rc := SquareToRowCol(uint8(sq))
		for d, dir := range kingDirs {
			row, col := rc.Row, rc.Col
			for i := 0; i < 7; i++ {
				row += dir.dr
				col += dir.dc
				if row < 0 || row >= 8 || col < 0 || col >= 8 {
					rays[sq][d][i] = -1
				} else {
					rays[sq][d][i] = int8(RowColToSquare(row, col))
				}
			}
		}
	}
	return
}

var rays = makeRays()

func kingValue(variant Variant) int {
	if variant == English {
		return 300
	}
	return 500
}

func centerBonus(col int) int {
	if col >= 3 && col <= 4 {
		return 5
	}
	return 0
}

func pawnDest(board Board, sq int, color Color) (count int) {
	first := 2
	if color == Black {
		first = 0
	}
	for d := first; d < first+2; d++ {
		to := rays[sq][d][0]
		if to >= 0 && board[to] == Empty {
			count++
		}
	}
	return
}

func kingDest(board Board, sq int, variant Variant) (count int) {
	for d := 0; d < 4; d++ {
		if variant == English {
			to := rays[sq][d][0]
			if to >= 0 && board[to] == Empty {
				count++
			}
		} else {
			for _, to := range rays[sq][d] {
				if to < 0 || board[to] != Empty {
					break
				}
				count++
			}
		}
	}
	return
}

func mobility(board Board, variant Variant) (score int) {
	for sq, piece := range board {
		switch piece {
		case WhitePawn:
			score += pawnDest(board, sq, White)
		case BlackPawn:
			score -= pawnDest(board, sq, Black)
		case WhiteKing:
			score += 3 * kingDest(board, sq, variant)
		case BlackKing:
			score -= 3 * kingDest(board, sq, variant)
		}
	}
	return
}

func promotionBonus(board Board, sq int, color Color) int {
	promotionRow := 6
	if color == Black {
		promotionRow = 1
	}
	if SquareToRowCol(uint8(sq)).Row == promotionRow && pawnDest(board, sq, color) > 0 {
		return 40
	}
	return 0
}

func structurePenalty(board Board, sq int, color Color) int {
	col := SquareToRowCol(uint8(sq)).Col
	if col != 0 && col != 7 {
		return 0
	}
	penalty := 10
	hasMove := pawnDest(board, sq, color) > 0
	hasCapture := false
	first := 2
	if color == Black {
		first = 0
	}
	for d := first; d < first+2; d++ {
		mid := rays[sq][d][0]
		if mid < 0 || board[mid] == Empty {
			continue
		}
		target, _ := PieceColor(board[mid])
		if target == color {
			continue
		}
		to := rays[sq][d][1]
		if to >= 0 && board[to] == Empty {
			hasCapture = true
			break
		}
	}
	if !hasMove && !hasCapture {
		penalty += 50
	}
	return -penalty
}

// Evaluate returns a score from the side-to-move perspective.
func Evaluate(board Board, turn Color, variant Variant) int {
	score := 0
	for sq, piece := range board {
		rc := SquareToRowCol(uint8(sq))
		switch piece {
		case WhitePawn:
			score += 100 + 10*rc.Row + promotionBonus(board, sq, White) +
				structurePenalty(board, sq, White)
		case BlackPawn:
			score -= 100 + 10*(7-rc.Row) + promotionBonus(board, sq, Black) +
				structurePenalty(board, sq, Black)
		case WhiteKing:
			score += kingValue(variant) + centerBonus(rc.Col)
		case BlackKing:
			score -= kingValue(variant) + centerBonus(rc.Col)
		}
	}
	score += mobility(board, variant)
	if turn == Black {
		return -score
	}
	return score
}
