package core

// Move represents an entire move, including a complete ordered capture chain.
// Unlike Zig's extern struct this Go struct has no guaranteed C ABI layout.
type Move struct {
	From, To    uint8
	Captured    [12]uint8
	NumCaptured uint8
}

// MoveList preserves Zig's fixed 256-move limit and avoids heap allocation.
type MoveList struct {
	Items [256]Move
	Len   int
}

func (moves *MoveList) Add(m Move) bool {
	if moves.Len == len(moves.Items) {
		return false
	}
	moves.Items[moves.Len] = m
	moves.Len++
	return true
}

func (moves *MoveList) Clear() { moves.Len = 0 }

func (moves *MoveList) Slice() []Move { return moves.Items[:moves.Len] }

func (m Move) IsCapture() bool { return m.NumCaptured > 0 }

// SameMove ignores unused slots in Captured, matching Zig's isLegalMove.
func SameMove(a, b Move) bool {
	if a.From != b.From || a.To != b.To || a.NumCaptured != b.NumCaptured {
		return false
	}
	for i := uint8(0); i < a.NumCaptured; i++ {
		if a.Captured[i] != b.Captured[i] {
			return false
		}
	}
	return true
}
