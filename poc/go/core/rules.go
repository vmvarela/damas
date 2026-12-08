package core

// Rules faithfully implement src/core/rules.zig, including Spanish
// flying kings, quantity/quality capture laws and chained captures.
type Variant uint8

const (
	English Variant = iota
	Spanish
)

type direction struct{ dr, dc int }

var (
	kingDirs  = [...]direction{{-1, -1}, {-1, 1}, {1, -1}, {1, 1}}
	whiteDirs = [...]direction{{1, -1}, {1, 1}}
	blackDirs = [...]direction{{-1, -1}, {-1, 1}}
)

func pieceDirs(piece Piece) []direction {
	switch piece {
	case WhitePawn:
		return whiteDirs[:]
	case BlackPawn:
		return blackDirs[:]
	case WhiteKing, BlackKing:
		return kingDirs[:]
	default:
		return nil
	}
}

func nextSquare(rc RowCol, d direction) (RowCol, bool) {
	dest := RowCol{rc.Row + d.dr, rc.Col + d.dc}
	return dest, dest.Row >= 0 && dest.Row < 8 && dest.Col >= 0 && dest.Col < 8
}

func generateCaptures(board Board, at, start uint8, turn Color,
	visited *[32]bool, captured *[12]uint8, num uint8, moves *MoveList, variant Variant) {
	piece := board[start]
	if num > 0 && !IsKing(piece) {
		lastRow := 7
		if turn == Black {
			lastRow = 0
		}
		if SquareToRowCol(at).Row == lastRow {
			moves.Add(Move{From: start, To: at, Captured: *captured, NumCaptured: num})
			return
		}
	}

	made := false
	rc := SquareToRowCol(at)
	if variant == Spanish && IsKing(piece) {
		// The origin contains the moving king in the copied board, but it
		// is passable when a capture chain doubles back through that square.
		for _, d := range kingDirs {
			scan, ok := nextSquare(rc, d)
			enemy := -1
			for ok {
				sq := int(RowColToSquare(scan.Row, scan.Col))
				if sq == int(start) {
					scan, ok = nextSquare(scan, d)
					continue
				}
				if board[sq] != Empty {
					color, _ := PieceColor(board[sq])
					if color == turn {
						break
					}
					enemy = sq
					break
				}
				scan, ok = nextSquare(scan, d)
			}
			if enemy < 0 {
				continue
			}
			landing, ok := nextSquare(SquareToRowCol(uint8(enemy)), d)
			for ok {
				to := RowColToSquare(landing.Row, landing.Col)
				if board[to] != Empty {
					break
				}
				if !visited[to] {
					visited[to] = true
					captured[num] = uint8(enemy)
					next := board
					next[enemy] = Empty
					generateCaptures(next, to, start, turn, visited,
						captured, num+1, moves, variant)
					visited[to] = false
					made = true
				}
				landing, ok = nextSquare(landing, d)
			}
		}
	} else {
		// Pawns capture forward only in both rulesets. English kings
		// jump a single neighboring opponent in any diagonal direction.
		for _, d := range pieceDirs(piece) {
			mid, ok := nextSquare(rc, d)
			if !ok {
				continue
			}
			landing, ok := nextSquare(mid, d)
			if !ok {
				continue
			}
			midSq := RowColToSquare(mid.Row, mid.Col)
			to := RowColToSquare(landing.Row, landing.Col)
			if board[midSq] == Empty || board[to] != Empty || visited[to] {
				continue
			}
			midColor, _ := PieceColor(board[midSq])
			if midColor != Opponent(turn) {
				continue
			}
			visited[to] = true
			captured[num] = midSq
			next := board
			next[midSq] = Empty
			generateCaptures(next, to, start, turn, visited,
				captured, num+1, moves, variant)
			visited[to] = false
			made = true
		}
	}
	if !made && num > 0 {
		moves.Add(Move{From: start, To: at, Captured: *captured, NumCaptured: num})
	}
}

func kingsCaptured(board Board, m Move) int {
	count := 0
	for i := uint8(0); i < m.NumCaptured; i++ {
		if IsKing(board[m.Captured[i]]) {
			count++
		}
	}
	return count
}

func applyCaptureLaws(board Board, moves *MoveList) {
	if moves.Len == 0 {
		return
	}
	maxCount := uint8(0)
	for _, m := range moves.Slice() {
		if m.NumCaptured > maxCount {
			maxCount = m.NumCaptured
		}
	}
	maxKings := 0
	for _, m := range moves.Slice() {
		if m.NumCaptured == maxCount && kingsCaptured(board, m) > maxKings {
			maxKings = kingsCaptured(board, m)
		}
	}
	write := 0
	for _, m := range moves.Slice() {
		if m.NumCaptured == maxCount && kingsCaptured(board, m) == maxKings {
			moves.Items[write] = m
			write++
		}
	}
	moves.Len = write

	// Convergent chains may have the same externally visible transformation.
	unique := 0
	for _, m := range moves.Slice() {
		duplicate := false
		for j := 0; j < unique; j++ {
			if SameMove(moves.Items[j], m) {
				duplicate = true
				break
			}
		}
		if !duplicate {
			moves.Items[unique] = m
			unique++
		}
	}
	moves.Len = unique
}

// GenerateMoves overwrites moves with all legal complete moves.
// Any capture suppresses quiet moves; Spanish captures are quantity/quality-filtered.
func GenerateMoves(board Board, turn Color, variant Variant, moves *MoveList) {
	moves.Clear()
	for sq, piece := range board {
		color, ok := PieceColor(piece)
		if !ok || color != turn {
			continue
		}
		var visited [32]bool
		var captured [12]uint8
		visited[sq] = true
		generateCaptures(board, uint8(sq), uint8(sq), turn,
			&visited, &captured, 0, moves, variant)
	}
	if variant == Spanish {
		applyCaptureLaws(board, moves)
	}
	if moves.Len > 0 {
		return
	}

	for sq, piece := range board {
		color, ok := PieceColor(piece)
		if !ok || color != turn {
			continue
		}
		rc := SquareToRowCol(uint8(sq))
		if variant == Spanish && IsKing(piece) {
			for _, d := range kingDirs {
				next, ok := nextSquare(rc, d)
				for ok {
					to := RowColToSquare(next.Row, next.Col)
					if board[to] != Empty {
						break
					}
					moves.Add(Move{From: uint8(sq), To: to})
					next, ok = nextSquare(next, d)
				}
			}
		} else {
			for _, d := range pieceDirs(piece) {
				next, ok := nextSquare(rc, d)
				if !ok {
					continue
				}
				to := RowColToSquare(next.Row, next.Col)
				if board[to] == Empty {
					moves.Add(Move{From: uint8(sq), To: to})
				}
			}
		}
	}
}

func ApplyMove(board *Board, m Move) {
	piece := board[m.From]
	board[m.From] = Empty
	board[m.To] = piece
	for i := uint8(0); i < m.NumCaptured; i++ {
		board[m.Captured[i]] = Empty
	}
	row := SquareToRowCol(m.To).Row
	if piece == WhitePawn && row == 7 {
		board[m.To] = WhiteKing
	} else if piece == BlackPawn && row == 0 {
		board[m.To] = BlackKing
	}
}

func IsLegalMove(board Board, turn Color, m Move, variant Variant) bool {
	var legal MoveList
	GenerateMoves(board, turn, variant, &legal)
	for _, candidate := range legal.Slice() {
		if SameMove(candidate, m) {
			return true
		}
	}
	return false
}

func HasAnyMove(board Board, turn Color, variant Variant) bool {
	var legal MoveList
	GenerateMoves(board, turn, variant, &legal)
	return legal.Len > 0
}
