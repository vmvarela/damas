package core

import "errors"

const (
	MaxDepth         = 24
	mateScore        = 100_000
	mateMargin       = 1024
	negativeInfinity = -2_147_483_647
	positiveInfinity = 2_147_483_647
)

var ErrNoMoves = errors.New("no legal moves")

// SearchState mirrors Zig's input clock and historical position counters.
// The caller owns the map; search only reads it.
type SearchState struct {
	HalfmoveClock int
	History       map[uint64]uint8
}

type SearchResult struct {
	Move  Move
	Score int
	Depth int
	Nodes uint64
}

type searchContext struct {
	TT      transpositionTable
	Variant Variant
	Nodes   uint64
	Path    [MaxDepth + 2]uint64
	History map[uint64]uint8
}

func pieceValue(piece Piece) int {
	switch piece {
	case WhitePawn, BlackPawn:
		return 100
	case WhiteKing, BlackKing:
		return 300
	default:
		return 0
	}
}

func movePriority(m Move, board Board, suggested *Move) int {
	if suggested != nil && suggested.From == m.From &&
		suggested.To == m.To && suggested.NumCaptured == m.NumCaptured {
		return 1_000_000
	}
	if m.NumCaptured > 0 {
		return pieceValue(board[m.Captured[0]])*10 - pieceValue(board[m.From])
	}
	return 0
}

func orderMoves(moves *MoveList, board Board, suggested *Move) {
	// Stable descending insertion sort matches the Nim POC's order.
	for i := 1; i < moves.Len; i++ {
		move := moves.Items[i]
		priority := movePriority(move, board, suggested)
		j := i
		for j > 0 && movePriority(moves.Items[j-1], board, suggested) < priority {
			moves.Items[j] = moves.Items[j-1]
			j--
		}
		moves.Items[j] = move
	}
}

func nodeScoreToTT(score, ply int) int {
	if score >= mateScore-mateMargin {
		return score + ply
	}
	if score <= -mateScore+mateMargin {
		return score - ply
	}
	return score
}

func ttScoreToNode(score, ply int) int {
	if score >= mateScore-mateMargin {
		return score - ply
	}
	if score <= -mateScore+mateMargin {
		return score + ply
	}
	return score
}

func hasAnyPiece(board Board, color Color) bool {
	for _, piece := range board {
		c, ok := PieceColor(piece)
		if ok && c == color {
			return true
		}
	}
	return false
}

func repeatCount(ctx *searchContext, key uint64, ply, repBase int) int {
	result := int(ctx.History[key])
	for i := repBase; i <= ply; i++ {
		if ctx.Path[i] == key {
			result++
		}
	}
	return result
}

// childScore applies irreversible-state and draw logic *before* recursion.
func childScore(board Board, turn Color, m Move, depth, alpha, beta,
	ply, clock, repBase int, parentKey uint64, ctx *searchContext) int {
	child := board
	ApplyMove(&child, m)
	key := UpdateHash(board, m, parentKey)
	promoted := IsKing(child[m.To]) && !IsKing(board[m.From])
	irreversible := m.NumCaptured > 0 || promoted
	nextClock := 0
	if !irreversible {
		nextClock = clock + 1
		if nextClock > 65_535 {
			nextClock = 65_535
		}
	}
	if nextClock >= 80 {
		return 0
	}
	if !irreversible && repeatCount(ctx, key, ply, repBase) >= 2 {
		return 0
	}

	ctx.Path[ply+1] = key
	nextBase := repBase
	if irreversible {
		nextBase = ply + 1
	}
	return -negamax(child, Opponent(turn), depth-1, -beta, -alpha,
		ply+1, nextClock, nextBase, key, ctx)
}

func negamax(board Board, turn Color, depth, alphaInput, betaInput,
	ply, clock, repBase int, key uint64, ctx *searchContext) int {
	ctx.Nodes++
	var legal MoveList
	GenerateMoves(board, turn, ctx.Variant, &legal)
	if legal.Len == 0 {
		if hasAnyPiece(board, turn) {
			return 0 // Stalemate, not mate
		}
		return -mateScore + ply
	}
	if depth == 0 {
		return Evaluate(board, turn, ctx.Variant)
	}

	alpha, beta := alphaInput, betaInput
	cached, ok := ctx.TT.Get(key)
	if ok && cached.Depth >= depth {
		score := ttScoreToNode(cached.Score, ply)
		switch cached.Flag {
		case Exact:
			return score
		case LowerBound:
			if score > alpha {
				alpha = score
			}
		case UpperBound:
			if score < beta {
				beta = score
			}
		}
		if alpha >= beta {
			return score
		}
	}

	var suggestion *Move
	if ok {
		suggestion = &cached.Move
	}
	orderMoves(&legal, board, suggestion)

	best := negativeInfinity
	var chosen Move
	for _, m := range legal.Slice() {
		score := childScore(board, turn, m, depth, alpha, beta,
			ply, clock, repBase, key, ctx)
		if score > best {
			best = score
			chosen = m
		}
		if score > alpha {
			alpha = score
		}
		if alpha >= beta {
			break
		}
	}

	flag := UpperBound
	if best > alphaInput {
		flag = Exact
	}
	if alpha >= beta {
		flag = LowerBound
	}
	ctx.TT.Put(ttEntry{
		Key: key, Depth: depth, Score: nodeScoreToTT(best, ply),
		Flag: flag, Move: chosen,
	})
	return best
}

// SearchDepth mirrors Nim's fixed-depth stage, with a fresh 2^16-slot TT.
// Timed iterative deepening and cancellation are intentionally out of scope.
func SearchDepth(board Board, turn Color, depth int, variant Variant,
	state SearchState) (SearchResult, error) {
	if depth < 1 {
		depth = 1
	} else if depth > MaxDepth {
		depth = MaxDepth
	}
	var legal MoveList
	GenerateMoves(board, turn, variant, &legal)
	if legal.Len == 0 {
		return SearchResult{}, ErrNoMoves
	}
	ctx := searchContext{
		TT: newTable(1 << 16), Variant: variant, History: state.History,
	}
	key := PositionHash(board, turn)
	best := negativeInfinity
	chosen := legal.Items[0]
	alpha := negativeInfinity
	for _, m := range legal.Slice() {
		score := childScore(board, turn, m, depth, alpha, positiveInfinity,
			0, state.HalfmoveClock, 1, key, &ctx)
		if score > best {
			best = score
			chosen = m
		}
		if score > alpha {
			alpha = score
		}
	}
	return SearchResult{chosen, best, depth, ctx.Nodes}, nil
}
