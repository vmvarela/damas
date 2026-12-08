package core

// Board is the 32 playable squares of an 8x8 board, in row-major order.
// White moves toward increasing rows; black toward decreasing rows.
type Board [32]Piece

type Color uint8

const (
	White Color = iota
	Black
)

type Piece uint8

const (
	Empty Piece = iota
	WhitePawn
	WhiteKing
	BlackPawn
	BlackKing
)

type RowCol struct{ Row, Col int }

func RowColToSquare(row, col int) uint8 {
	// Caller must pass a playable square: (row+col)%2 == 0.
	return uint8(row*4 + col/2)
}

func SquareToRowCol(sq uint8) RowCol {
	row := int(sq) / 4
	return RowCol{row, (int(sq)%4)*2 + row%2}
}

func InitialBoard() (board Board) {
	for row := 0; row < 3; row++ {
		for col := row % 2; col < 8; col += 2 {
			board[RowColToSquare(row, col)] = WhitePawn
		}
	}
	for row := 5; row < 8; row++ {
		for col := row % 2; col < 8; col += 2 {
			board[RowColToSquare(row, col)] = BlackPawn
		}
	}
	return
}

func Opponent(color Color) Color {
	if color == White {
		return Black
	}
	return White
}

func IsKing(piece Piece) bool { return piece == WhiteKing || piece == BlackKing }

func PieceColor(piece Piece) (Color, bool) {
	switch piece {
	case WhitePawn, WhiteKing:
		return White, true
	case BlackPawn, BlackKing:
		return Black, true
	default:
		return White, false
	}
}

// BoardToASCII matches Zig's 64-byte row-major representation.
func BoardToASCII(board Board) (out [64]byte) {
	for row := 0; row < 8; row++ {
		for col := 0; col < 8; col++ {
			i := row*8 + col
			if (row+col)%2 == 1 {
				out[i] = ' '
				continue
			}
			switch board[RowColToSquare(row, col)] {
			case Empty:
				out[i] = '.'
			case WhitePawn:
				out[i] = 'w'
			case WhiteKing:
				out[i] = 'W'
			case BlackPawn:
				out[i] = 'b'
			case BlackKing:
				out[i] = 'B'
			}
		}
	}
	return
}
