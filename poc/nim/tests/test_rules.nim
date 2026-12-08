## Behavioral fixtures transcribed from the Zig board/move/rules tests.
## These establish a shared baseline; they do not prove full parity.

import std/unittest
import ../src/board, ../src/moves, ../src/rules

suite "Nim POC: board and move contracts":
  test "opening board and ASCII representation":
    let b = initialBoard()
    var whiteCount, blackCount: int
    for p in b:
      case p
      of whitePawn: inc whiteCount
      of blackPawn: inc blackCount
      else: discard
    check whiteCount == 12
    check blackCount == 12
    check b[rowColToSquare(2, 6)] == whitePawn
    check b[rowColToSquare(5, 1)] == blackPawn
    let ascii = boardToAscii(b)
    check ascii.len == 64
    check ascii[0] == 'w'
    check ascii[1] == ' '
    check ascii[24] == ' '
    check ascii[25] == '.'
    check ascii[57] == 'b'

  test "32 playable squares round-trip":
    for sq in 0..<32:
      let rc = squareToRowCol(sq)
      check rowColToSquare(rc.row, rc.col) == sq
    for row in 0..7:
      for col in 0..7:
        if (row + col) mod 2 == 0:
          let rc = squareToRowCol(rowColToSquare(row, col))
          check rc.row == row
          check rc.col == col

  test "move list preserves a full capture chain and capacity":
    var list: MoveList
    let m = Move(fromSq: 9, toSq: 18, numCaptured: 1)
    check list.add(m)
    check list.len == 1
    check isCapture(list.items[0])
    check sameMove(m, list.items[0])
    for i in 1..<256:
      check list.add(Move(fromSq: i mod 32, toSq: 13))
    check list.len == 256
    check not list.add(m)
    list.clear()
    check list.len == 0

suite "Nim POC: English rules":
  test "opening position has seven white moves":
    var list: MoveList
    generateMoves(initialBoard(), white, list, english)
    check list.len == 7
    for i in 0..<list.len:
      check not isCapture(list.items[i])

  test "mandatory capture suppresses quiet moves":
    var b: Board32
    b[rowColToSquare(2, 2)] = whitePawn
    b[rowColToSquare(2, 6)] = whitePawn
    b[rowColToSquare(3, 3)] = blackPawn
    var list: MoveList
    generateMoves(b, white, list, english)
    check list.len == 1
    let m = list.items[0]
    check m.fromSq == rowColToSquare(2, 2)
    check m.toSq == rowColToSquare(4, 4)
    check m.numCaptured == 1
    check m.captured[0] == rowColToSquare(3, 3)

  test "complete multi-jump captures both enemies":
    var b: Board32
    b[rowColToSquare(2, 2)] = whitePawn
    b[rowColToSquare(3, 3)] = blackPawn
    b[rowColToSquare(5, 5)] = blackPawn
    var list: MoveList
    generateMoves(b, white, list, english)
    check list.len == 1
    let m = list.items[0]
    check m.toSq == rowColToSquare(6, 6)
    check m.numCaptured == 2
    check m.captured[0] == rowColToSquare(3, 3)
    check m.captured[1] == rowColToSquare(5, 5)
    check isLegalMove(b, white, m, english)
    check not isLegalMove(b, black, m, english)
    applyMove(b, m)
    check b[rowColToSquare(6, 6)] == whitePawn
    check b[rowColToSquare(3, 3)] == empty
    check b[rowColToSquare(5, 5)] == empty

  test "pawn cannot capture backwards":
    var b: Board32
    b[rowColToSquare(3, 3)] = whitePawn
    b[rowColToSquare(2, 2)] = blackPawn
    var list: MoveList
    generateMoves(b, white, list, english)
    check list.len == 2
    for i in 0..<list.len:
      check not isCapture(list.items[i])
      check squareToRowCol(list.items[i].toSq).row == 4

  test "king moves backwards and promotion works":
    var b: Board32
    b[rowColToSquare(4, 4)] = whiteKing
    var list: MoveList
    generateMoves(b, white, list, english)
    check list.len == 4
    b = default(Board32)
    b[rowColToSquare(6, 6)] = whitePawn
    generateMoves(b, white, list, english)
    check list.len == 2
    applyMove(b, list.items[0])
    check b[list.items[0].toSq] == whiteKing

suite "Nim POC: Spanish rules":
  test "flying king has thirteen quiet destinations":
    var b: Board32
    b[rowColToSquare(4, 4)] = whiteKing
    var list: MoveList
    generateMoves(b, white, list, spanish)
    check list.len == 13

  test "flying king chooses any clear landing beyond enemy":
    var b: Board32
    b[rowColToSquare(1, 1)] = whiteKing
    b[rowColToSquare(3, 3)] = blackPawn
    var list: MoveList
    generateMoves(b, white, list, spanish)
    check list.len == 4
    for i in 0..<list.len:
      check isCapture(list.items[i])
      check list.items[i].captured[0] == rowColToSquare(3, 3)

  test "quantity law retains the longest capture chain":
    var b: Board32
    b[rowColToSquare(2, 2)] = whitePawn
    b[rowColToSquare(3, 3)] = blackPawn
    b[rowColToSquare(5, 5)] = blackPawn
    b[rowColToSquare(4, 0)] = whitePawn
    b[rowColToSquare(5, 1)] = blackPawn
    var list: MoveList
    generateMoves(b, white, list, spanish)
    check list.len == 1
    check list.items[0].numCaptured == 2
    check list.items[0].toSq == rowColToSquare(6, 6)
