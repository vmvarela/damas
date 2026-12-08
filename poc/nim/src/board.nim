## Board representation shared by the native and JavaScript POC.
## Playable squares are the 32 dark squares of an 8x8 board.
## White moves towards increasing rows; black towards decreasing rows.

import std/options

type
  Color* = enum
    white, black

  Piece* = enum
    empty, whitePawn, whiteKing, blackPawn, blackKing

  Board32* = array[32, Piece]

  RowCol* = object
    row*, col*: int

func rowColToSquare*(row, col: int): int =
  ## The caller must pass a playable square: (row + col) mod 2 == 0.
  row * 4 + col div 2

func squareToRowCol*(sq: int): RowCol =
  let row = sq div 4
  RowCol(row: row, col: (sq mod 4) * 2 + row mod 2)

func initialBoard*(): Board32 =
  for row in 0..2:
    for col in countup(row mod 2, 7, 2):
      result[rowColToSquare(row, col)] = whitePawn
  for row in 5..7:
    for col in countup(row mod 2, 7, 2):
      result[rowColToSquare(row, col)] = blackPawn

func opponent*(color: Color): Color =
  if color == white: black else: white

func isKing*(piece: Piece): bool =
  piece in {whiteKing, blackKing}

func pieceColor*(piece: Piece): Option[Color] =
  case piece
  of empty: none(Color)
  of whitePawn, whiteKing: some(white)
  of blackPawn, blackKing: some(black)

func boardToAscii*(board: Board32): array[64, char] =
  ## Same 64-character, row-major format as src/core/board.zig.
  for row in 0..7:
    for col in 0..7:
      let offset = row * 8 + col
      if (row + col) mod 2 == 1:
        result[offset] = ' '
      else:
        let sq = rowColToSquare(row, col)
        result[offset] = case board[sq]
          of empty: '.'
          of whitePawn: 'w'
          of whiteKing: 'W'
          of blackPawn: 'b'
          of blackKing: 'B'
