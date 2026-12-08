## Reference rules port from src/core/rules.zig.
## Both variants have mandatory captures and forward-only pawn captures.
## Spanish kings fly; mandatory chains follow quantity then quality laws.
## Keep this module independent of OS, networking, and JavaScript bindings.

import std/options
import board, moves

type
  Variant* = enum
    english, spanish

  Direction = tuple[dr, dc: int]

const
  KingDirs: array[4, Direction] = [
    (dr: -1, dc: -1), (dr: -1, dc: 1),
    (dr: 1, dc: -1), (dr: 1, dc: 1)
  ]
  WhiteDirs: array[2, Direction] = [
    (dr: 1, dc: -1), (dr: 1, dc: 1)
  ]
  BlackDirs: array[2, Direction] = [
    (dr: -1, dc: -1), (dr: -1, dc: 1)
  ]

iterator pieceDirs(piece: Piece): Direction =
  case piece
  of whitePawn:
    for d in WhiteDirs: yield d
  of blackPawn:
    for d in BlackDirs: yield d
  of whiteKing, blackKing:
    for d in KingDirs: yield d
  of empty:
    discard

func step(rc: RowCol, d: Direction): RowCol =
  RowCol(row: rc.row + d.dr, col: rc.col + d.dc)

func onBoard(rc: RowCol): bool =
  rc.row >= 0 and rc.row < 8 and rc.col >= 0 and rc.col < 8

proc genCaptures(
    board: Board32,
    atSq, startSq: int,
    turn: Color,
    visited: var array[32, bool],
    captured: var array[12, int],
    num: int,
    moves: var MoveList,
    variant: Variant
  ) =
  let piece = board[startSq]
  if num > 0 and not isKing(piece):
    let finalRow = if turn == white: 7 else: 0
    if squareToRowCol(atSq).row == finalRow:
      discard moves.add(Move(
        fromSq: startSq, toSq: atSq,
        captured: captured, numCaptured: num
      ))
      return

  var made = false
  let rc = squareToRowCol(atSq)

  if variant == spanish and isKing(piece):
    # Flying kings may cross a previously visited landing square, but may
    # never land on it again. The origin is vacated during a capture chain.
    for d in KingDirs:
      var scan = step(rc, d)
      var enemy = -1
      while onBoard(scan):
        let sq = rowColToSquare(scan.row, scan.col)
        if sq == startSq:
          scan = step(scan, d)
          continue
        if board[sq] != empty:
          if pieceColor(board[sq]).get() == turn:
            break
          enemy = sq
          break
        scan = step(scan, d)
      if enemy < 0:
        continue

      var landing = step(squareToRowCol(enemy), d)
      while onBoard(landing):
        let toSq = rowColToSquare(landing.row, landing.col)
        if board[toSq] != empty:
          break
        if not visited[toSq]:
          visited[toSq] = true
          captured[num] = enemy
          var nextBoard = board
          nextBoard[enemy] = empty
          genCaptures(nextBoard, toSq, startSq, turn, visited,
                      captured, num + 1, moves, variant)
          visited[toSq] = false
          made = true
        landing = step(landing, d)
  else:
    # Non-flying kings and pawns jump exactly two diagonal squares.
    for d in pieceDirs(piece):
      let mid = step(rc, d)
      let landing = step(mid, d)
      if not onBoard(mid) or not onBoard(landing):
        continue
      let midSq = rowColToSquare(mid.row, mid.col)
      let toSq = rowColToSquare(landing.row, landing.col)
      if board[midSq] == empty or board[toSq] != empty or visited[toSq]:
        continue
      if pieceColor(board[midSq]).get() != opponent(turn):
        continue
      visited[toSq] = true
      captured[num] = midSq
      var nextBoard = board
      nextBoard[midSq] = empty
      genCaptures(nextBoard, toSq, startSq, turn, visited,
                  captured, num + 1, moves, variant)
      visited[toSq] = false
      made = true

  if not made and num > 0:
    discard moves.add(Move(
      fromSq: startSq, toSq: atSq,
      captured: captured, numCaptured: num
    ))

func kingsCaptured(board: Board32, m: Move): int =
  for i in 0..<m.numCaptured:
    if isKing(board[m.captured[i]]):
      inc result

proc applyCaptureLaws(board: Board32, moves: var MoveList) =
  if moves.len == 0:
    return
  var maxCaptured = 0
  for i in 0..<moves.len:
    maxCaptured = max(maxCaptured, moves.items[i].numCaptured)

  var maxKings = 0
  for i in 0..<moves.len:
    let m = moves.items[i]
    if m.numCaptured == maxCaptured:
      maxKings = max(maxKings, kingsCaptured(board, m))

  var count = 0
  for i in 0..<moves.len:
    let m = moves.items[i]
    if m.numCaptured == maxCaptured and kingsCaptured(board, m) == maxKings:
      moves.items[count] = m
      inc count
  moves.len = count

  # Convergent flying-king chains may have the same externally visible move.
  var unique = 0
  for i in 0..<moves.len:
    let m = moves.items[i]
    var duplicate = false
    for j in 0..<unique:
      if sameMove(moves.items[j], m):
        duplicate = true
        break
    if not duplicate:
      moves.items[unique] = m
      inc unique
  moves.len = unique

proc generateMoves*(
    board: Board32, turn: Color, moves: var MoveList, variant: Variant
  ) =
  moves.clear()

  for sq in 0..<board.len:
    let piece = board[sq]
    if piece == empty or pieceColor(piece).get() != turn:
      continue
    var visited: array[32, bool]
    var captured: array[12, int]
    visited[sq] = true
    genCaptures(board, sq, sq, turn, visited, captured, 0, moves, variant)

  if variant == spanish:
    applyCaptureLaws(board, moves)
  if moves.len > 0:
    return

  for sq in 0..<board.len:
    let piece = board[sq]
    if piece == empty or pieceColor(piece).get() != turn:
      continue
    let origin = squareToRowCol(sq)
    if variant == spanish and isKing(piece):
      for d in KingDirs:
        var landing = step(origin, d)
        while onBoard(landing):
          let toSq = rowColToSquare(landing.row, landing.col)
          if board[toSq] != empty:
            break
          discard moves.add(Move(fromSq: sq, toSq: toSq))
          landing = step(landing, d)
    else:
      for d in pieceDirs(piece):
        let landing = step(origin, d)
        if not onBoard(landing):
          continue
        let toSq = rowColToSquare(landing.row, landing.col)
        if board[toSq] == empty:
          discard moves.add(Move(fromSq: sq, toSq: toSq))

proc applyMove*(board: var Board32, m: Move) =
  let piece = board[m.fromSq]
  board[m.fromSq] = empty
  board[m.toSq] = piece
  for i in 0..<m.numCaptured:
    board[m.captured[i]] = empty
  let endRow = squareToRowCol(m.toSq).row
  if piece == whitePawn and endRow == 7:
    board[m.toSq] = whiteKing
  elif piece == blackPawn and endRow == 0:
    board[m.toSq] = blackKing

proc isLegalMove*(
    board: Board32, turn: Color, m: Move, variant: Variant
  ): bool =
  var legal: MoveList
  generateMoves(board, turn, legal, variant)
  for i in 0..<legal.len:
    if sameMove(legal.items[i], m):
      return true

proc hasAnyMove*(board: Board32, turn: Color, variant: Variant): bool =
  var legal: MoveList
  generateMoves(board, turn, legal, variant)
  legal.len > 0
