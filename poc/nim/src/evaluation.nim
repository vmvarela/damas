## Positional evaluation, intentionally equivalent to src/core/engine/minimax.zig.
## Exports evaluate() so the same exact-value Zig regression corpus can be used.
import std/options
import board, rules

const
  PawnValue = 100
  EnglishKingValue = 300
  SpanishKingValue = 500
  Dirs: array[4, tuple[dr, dc: int]] = [
    (dr: -1, dc: -1), (dr: -1, dc: 1),
    (dr: 1, dc: -1), (dr: 1, dc: 1)
  ]

type Rays = array[32, array[4, array[7, int]]]

func makeRays(): Rays =
  for sq in 0..<32:
    let rc = squareToRowCol(sq)
    for d in 0..<4:
      var row = rc.row
      var col = rc.col
      for k in 0..<7:
        row += Dirs[d].dr
        col += Dirs[d].dc
        if row < 0 or row >= 8 or col < 0 or col >= 8:
          result[sq][d][k] = -1
        else:
          result[sq][d][k] = rowColToSquare(row, col)

let Ray = makeRays()

func kingValue(variant: Variant): int =
  if variant == english: EnglishKingValue else: SpanishKingValue

func centerBonus(col: int): int =
  if col in 3..4: 5 else: 0

func pawnDest(board: Board32, sq: int, color: Color): int =
  let first = if color == white: 2 else: 0
  for d in first..(first + 1):
    let target = Ray[sq][d][0]
    if target >= 0 and board[target] == empty:
      inc result

func kingDest(board: Board32, sq: int, variant: Variant): int =
  for d in 0..<4:
    if variant == english:
      let target = Ray[sq][d][0]
      if target >= 0 and board[target] == empty:
        inc result
    else:
      for target in Ray[sq][d]:
        if target < 0 or board[target] != empty:
          break
        inc result

func mobility(board: Board32, variant: Variant): int =
  for sq, piece in board:
    case piece
    of whitePawn: result += pawnDest(board, sq, white)
    of blackPawn: result -= pawnDest(board, sq, black)
    of whiteKing: result += 3 * kingDest(board, sq, variant)
    of blackKing: result -= 3 * kingDest(board, sq, variant)
    of empty: discard

func promotionBonus(board: Board32, sq: int, color: Color): int =
  let row = squareToRowCol(sq).row
  let promoRow = if color == white: 6 else: 1
  if row == promoRow and pawnDest(board, sq, color) > 0: 40 else: 0

func structurePenalty(board: Board32, sq: int, color: Color): int =
  let col = squareToRowCol(sq).col
  if col != 0 and col != 7:
    return 0
  var penalty = 10
  let hasMove = pawnDest(board, sq, color) > 0
  let first = if color == white: 2 else: 0
  var hasCapture = false
  for d in first..(first + 1):
    let mid = Ray[sq][d][0]
    if mid < 0 or board[mid] == empty:
      continue
    if pieceColor(board[mid]).get() == color:
      continue
    let landing = Ray[sq][d][1]
    if landing >= 0 and board[landing] == empty:
      hasCapture = true
      break
  if not hasMove and not hasCapture:
    penalty += 50
  -penalty

func evaluate*(board: Board32, turn: Color, variant: Variant): int =
  ## White-positive evaluation flipped exactly once for the current turn.
  var score = 0
  for sq, piece in board:
    let rc = squareToRowCol(sq)
    case piece
    of whitePawn:
      score += PawnValue + 10 * rc.row +
        promotionBonus(board, sq, white) + structurePenalty(board, sq, white)
    of blackPawn:
      score -= PawnValue + 10 * (7 - rc.row) +
        promotionBonus(board, sq, black) + structurePenalty(board, sq, black)
    of whiteKing:
      score += kingValue(variant) + centerBonus(rc.col)
    of blackKing:
      score -= kingValue(variant) + centerBonus(rc.col)
    of empty:
      discard
  score += mobility(board, variant)
  if turn == white: score else: -score
