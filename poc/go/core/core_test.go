package core

import (
	"math/rand"
	"testing"
)

func at(row, col int) uint8 { return RowColToSquare(row, col) }

func TestBoardRepresentation(t *testing.T) {
	b := InitialBoard()
	white, black := 0, 0
	for sq, piece := range b {
		switch piece {
		case WhitePawn:
			white++
			if SquareToRowCol(uint8(sq)).Row >= 3 {
				t.Fatalf("white pawn on unexpected row: %d", sq)
			}
		case BlackPawn:
			black++
			if SquareToRowCol(uint8(sq)).Row < 5 {
				t.Fatalf("black pawn on unexpected row: %d", sq)
			}
		}
	}
	if white != 12 || black != 12 {
		t.Fatalf("piece counts: white=%d black=%d", white, black)
	}
	for sq := 0; sq < 32; sq++ {
		rc := SquareToRowCol(uint8(sq))
		if at(rc.Row, rc.Col) != uint8(sq) {
			t.Fatalf("round-trip failed for %d", sq)
		}
	}
	ascii := BoardToASCII(b)
	if ascii[0] != 'w' || ascii[1] != ' ' || ascii[25] != '.' || ascii[57] != 'b' {
		t.Fatal("ASCII board does not match Zig")
	}
}

func TestMoveCapacityAndEquality(t *testing.T) {
	var list MoveList
	first := Move{From: 9, To: 18, NumCaptured: 1}
	first.Captured[0] = 13
	for i := 0; i < 256; i++ {
		if !list.Add(first) {
			t.Fatalf("capacity ended at %d", i)
		}
	}
	if list.Add(first) || list.Len != 256 {
		t.Fatal("expected fixed capacity of 256")
	}
	if !SameMove(first, list.Items[0]) || !first.IsCapture() {
		t.Fatal("capture move mismatch")
	}
	list.Clear()
	if list.Len != 0 {
		t.Fatal("clear must reset logical length")
	}
}

func TestEnglishRules(t *testing.T) {
	var list MoveList
	GenerateMoves(InitialBoard(), White, English, &list)
	if list.Len != 7 {
		t.Fatalf("opening has %d moves (want 7)", list.Len)
	}
	for _, m := range list.Slice() {
		if m.IsCapture() {
			t.Fatal("opening cannot capture")
		}
	}
	var b Board
	b[at(2, 2)] = WhitePawn
	b[at(2, 6)] = WhitePawn
	b[at(3, 3)] = BlackPawn
	GenerateMoves(b, White, English, &list)
	if list.Len != 1 || list.Items[0].NumCaptured != 1 ||
		list.Items[0].To != at(4, 4) {
		t.Fatalf("mandatory capture mismatch: %+v", list.Slice())
	}

	b = Board{}
	b[at(2, 2)] = WhitePawn
	b[at(3, 3)] = BlackPawn
	b[at(5, 5)] = BlackPawn
	GenerateMoves(b, White, English, &list)
	if list.Len != 1 || list.Items[0].NumCaptured != 2 ||
		list.Items[0].To != at(6, 6) {
		t.Fatalf("multiple captures mismatch: %+v", list.Slice())
	}
	if !IsLegalMove(b, White, list.Items[0], English) ||
		IsLegalMove(b, Black, list.Items[0], English) {
		t.Fatal("legality check mismatch")
	}
	ApplyMove(&b, list.Items[0])
	if b[at(3, 3)] != Empty || b[at(5, 5)] != Empty ||
		b[at(6, 6)] != WhitePawn {
		t.Fatal("capture move applied incorrectly")
	}
}

func TestPromotionAndBackwardCapture(t *testing.T) {
	var b Board
	b[at(6, 6)] = WhitePawn
	var list MoveList
	GenerateMoves(b, White, English, &list)
	if list.Len != 2 {
		t.Fatalf("promotion: got %d moves, want 2", list.Len)
	}
	ApplyMove(&b, list.Items[0])
	if b[list.Items[0].To] != WhiteKing {
		t.Fatal("pawn did not promote")
	}

	b = Board{}
	b[at(3, 3)] = WhitePawn
	b[at(2, 2)] = BlackPawn
	for _, v := range []Variant{English, Spanish} {
		GenerateMoves(b, White, v, &list)
		if list.Len != 2 {
			t.Fatalf("%v: pawn captured backward", v)
		}
		for _, m := range list.Slice() {
			if m.IsCapture() || SquareToRowCol(m.To).Row != 4 {
				t.Fatal("pawn must move forward")
			}
		}
	}
}

func TestSpanishFlyingKings(t *testing.T) {
	var b Board
	b[at(4, 4)] = WhiteKing
	var list MoveList
	GenerateMoves(b, White, Spanish, &list)
	if list.Len != 13 {
		t.Fatalf("flying king has %d quiet moves, want 13", list.Len)
	}
	b = Board{}
	b[at(1, 1)] = WhiteKing
	b[at(3, 3)] = BlackPawn
	GenerateMoves(b, White, Spanish, &list)
	if list.Len != 4 {
		t.Fatalf("flying capture has %d landings, want 4", list.Len)
	}
	for _, m := range list.Slice() {
		if m.NumCaptured != 1 || m.Captured[0] != at(3, 3) {
			t.Fatal("incorrect flying capture")
		}
	}
}

func TestSpanishQuantityLaw(t *testing.T) {
	var b Board
	b[at(2, 2)] = WhitePawn
	b[at(3, 3)] = BlackPawn
	b[at(5, 5)] = BlackPawn
	b[at(4, 0)] = WhitePawn
	b[at(5, 1)] = BlackPawn
	var list MoveList
	GenerateMoves(b, White, Spanish, &list)
	if list.Len != 1 || list.Items[0].NumCaptured != 2 ||
		list.Items[0].To != at(6, 6) {
		t.Fatalf("quantity law mismatch: %+v", list.Slice())
	}
}

func TestHashIncremental(t *testing.T) {
	var boards []Board
	boards = append(boards, InitialBoard())
	var b Board
	b[at(2, 2)] = WhitePawn
	b[at(3, 3)] = BlackPawn
	boards = append(boards, b)
	b[at(5, 5)] = BlackPawn
	boards = append(boards, b)
	b = Board{}
	b[at(6, 6)] = WhitePawn
	boards = append(boards, b)
	b = Board{}
	b[at(1, 1)] = BlackPawn
	boards = append(boards, b)
	b = Board{}
	b[at(4, 4)] = WhiteKing
	b[at(6, 6)] = BlackPawn
	boards = append(boards, b)

	compared := 0
	for _, b := range boards {
		for _, variant := range []Variant{English, Spanish} {
			for _, turn := range []Color{White, Black} {
				var moves MoveList
				GenerateMoves(b, turn, variant, &moves)
				parent := PositionHash(b, turn)
				if parent == 0 {
					t.Fatal("Zobrist key must be nonzero")
				}
				for _, m := range moves.Slice() {
					child := b
					ApplyMove(&child, m)
					got := UpdateHash(b, m, parent)
					want := PositionHash(child, Opponent(turn))
					if got != want {
						t.Fatalf("incremental hash mismatch: %016x / %016x", got, want)
					}
					compared++
				}
			}
		}
	}
	if compared < 50 {
		t.Fatalf("corpus too small: %d legal moves", compared)
	}
}

func TestGeneratedGamesHashAndLegality(t *testing.T) {
	// Deterministic legal playouts test far more positions than the fixtures.
	rng := rand.New(rand.NewSource(42))
	for _, variant := range []Variant{English, Spanish} {
		b, turn := InitialBoard(), White
		compared := 0
		for i := 0; i < 160; i++ {
			var moves MoveList
			GenerateMoves(b, turn, variant, &moves)
			if moves.Len == 0 {
				b, turn = InitialBoard(), White
				continue
			}
			m := moves.Items[rng.Intn(moves.Len)]
			if !IsLegalMove(b, turn, m, variant) {
				t.Fatalf("%v: generator produced illegal move", variant)
			}
			key := PositionHash(b, turn)
			next := b
			ApplyMove(&next, m)
			if UpdateHash(b, m, key) != PositionHash(next, Opponent(turn)) {
				t.Fatalf("%v: incremental hash failed on turn %d", variant, i)
			}
			b, turn = next, Opponent(turn)
			compared++
		}
		if compared < 100 {
			t.Fatalf("not enough generated positions for %v", variant)
		}
	}
}

func TestTranspositionDepthPreference(t *testing.T) {
	tt := newTable(256)
	tt.Put(ttEntry{Key: 42, Depth: 8, Score: 111, Flag: Exact})
	if e, ok := tt.Get(42); !ok || e.Score != 111 {
		t.Fatal("TT miss on identical key")
	}
	tt.Put(ttEntry{Key: 298, Depth: 4, Score: 222})
	if _, ok := tt.Get(298); ok {
		t.Fatal("shallower collision must not evict deeper entry")
	}
	tt.Put(ttEntry{Key: 298, Depth: 8, Score: 333})
	if e, ok := tt.Get(298); !ok || e.Score != 333 {
		t.Fatal("equal-depth collision should replace")
	}
	tt.Clear()
	if _, ok := tt.Get(298); ok {
		t.Fatal("clear must empty table")
	}
}

func TestZigEvaluationGoldenScores(t *testing.T) {
	check := func(b Board, variant Variant, score int) {
		t.Helper()
		if got := Evaluate(b, White, variant); got != score {
			t.Fatalf("eval = %d, want %d", got, score)
		}
		if got := Evaluate(b, Black, variant); got != -score {
			t.Fatalf("antisymmetry failed: got %d", got)
		}
	}
	check(InitialBoard(), English, 0)
	var b Board
	b[at(2, 2)] = WhitePawn
	b[at(4, 4)] = WhitePawn
	b[at(6, 6)] = BlackPawn
	check(b, English, 152)
	b = Board{}
	b[at(2, 2)] = WhitePawn
	b[at(5, 7)] = BlackPawn
	check(b, English, 11)
	b = Board{}
	b[at(6, 6)] = WhitePawn
	check(b, English, 202)
	b = Board{}
	b[at(0, 0)] = WhitePawn
	b[at(1, 1)] = WhitePawn
	check(b, English, 152)
	b = Board{}
	b[at(4, 4)] = WhiteKing
	check(b, Spanish, 544)
}

func TestSearchDepthMatchesZigRegression(t *testing.T) {
	var b Board
	b[at(2, 2)] = WhitePawn
	b[at(3, 3)] = BlackPawn
	r, err := SearchDepth(b, White, 3, English, SearchState{})
	if err != nil || r.Move.NumCaptured == 0 {
		t.Fatalf("must find forced capture: %+v %v", r, err)
	}

	r1, err := SearchDepth(InitialBoard(), White, 3, English, SearchState{})
	if err != nil {
		t.Fatal(err)
	}
	r2, _ := SearchDepth(InitialBoard(), White, 3, English, SearchState{})
	if !SameMove(r1.Move, r2.Move) || r1.Score != r2.Score || r1.Nodes == 0 {
		t.Fatal("fresh searches must be deterministic")
	}
	b = Board{}
	b[at(4, 4)] = WhitePawn
	b[at(5, 5)] = WhitePawn
	b[at(1, 1)] = BlackPawn
	r, _ = SearchDepth(b, White, 3, English, SearchState{HalfmoveClock: 79})
	if r.Score != 0 {
		t.Fatalf("80-ply clock draw = %d, want 0", r.Score)
	}
	b = Board{}
	b[at(2, 0)] = WhitePawn
	b[at(0, 0)] = BlackKing
	b[at(1, 1)] = BlackPawn
	b[at(0, 2)] = BlackPawn
	b[at(3, 1)] = BlackPawn
	r, _ = SearchDepth(b, White, 3, English, SearchState{})
	if r.Score != 0 {
		t.Fatalf("stalemate = %d, want 0", r.Score)
	}
}

func TestHistoryRepetitionDraw(t *testing.T) {
	var b Board
	b[at(4, 2)] = WhiteKing
	b[at(4, 6)] = BlackKing
	b[at(6, 6)] = BlackPawn
	var child Board
	child[at(3, 1)] = WhiteKing
	child[at(4, 6)] = BlackKing
	child[at(6, 6)] = BlackPawn
	key := PositionHash(child, Black)
	r, err := SearchDepth(b, White, 3, English,
		SearchState{History: map[uint64]uint8{key: 2}})
	if err != nil || r.Score != 0 {
		t.Fatalf("threefold history draw = %d, %v", r.Score, err)
	}
}

// Report actual allocations and ns/op for the Go engine independently.
func BenchmarkSearchDepth4(b *testing.B) {
	position := InitialBoard()
	state := SearchState{}
	b.ReportAllocs()
	for i := 0; i < b.N; i++ {
		r, err := SearchDepth(position, White, 4, English, state)
		if err != nil || r.Nodes == 0 {
			b.Fatal(err)
		}
	}
}

func BenchmarkSearchDepth5Spanish(b *testing.B) {
	position := InitialBoard()
	state := SearchState{}
	b.ReportAllocs()
	for i := 0; i < b.N; i++ {
		r, err := SearchDepth(position, White, 5, Spanish, state)
		if err != nil || r.Nodes == 0 {
			b.Fatal(err)
		}
	}
}
