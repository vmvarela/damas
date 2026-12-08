## Search and hash regression tests, grounded in existing Zig fixtures.
import std/[unittest, options]
import ../src/board, ../src/moves, ../src/rules
import ../src/zobrist, ../src/transposition, ../src/evaluation, ../src/minimax

suite "Nim search POC: deterministic Zobrist":
  test "hash changes with side and position":
    var b = initialBoard()
    let h = positionHash(b, white)
    check h != 0'u64
    check h == positionHash(b, white)
    check h != positionHash(b, black)
    b[rowColToSquare(2, 0)] = empty
    check h != positionHash(b, white)

  test "incremental hashes match recomputation for both variants":
    var states: seq[Board32] = @[initialBoard()]
    var b: Board32
    b[rowColToSquare(2, 2)] = whitePawn
    b[rowColToSquare(3, 3)] = blackPawn
    states.add b
    b = default(Board32)
    b[rowColToSquare(2, 2)] = whitePawn
    b[rowColToSquare(3, 3)] = blackPawn
    b[rowColToSquare(5, 5)] = blackPawn
    states.add b
    b = default(Board32)
    b[rowColToSquare(5, 5)] = whitePawn
    b[rowColToSquare(6, 6)] = blackPawn
    states.add b
    b = default(Board32)
    b[rowColToSquare(1, 1)] = blackPawn
    states.add b
    b = default(Board32)
    b[rowColToSquare(4, 4)] = whiteKing
    b[rowColToSquare(6, 6)] = blackPawn
    states.add b

    var compared = 0
    for b in states:
      for variant in [english, spanish]:
        for turn in [white, black]:
          var list: MoveList
          generateMoves(b, turn, list, variant)
          let parent = positionHash(b, turn)
          for i in 0..<list.len:
            let m = list.items[i]
            var child = b
            applyMove(child, m)
            check updateHash(b, m, parent) ==
              positionHash(child, opponent(turn))
            inc compared
    check compared > 50

suite "Nim search POC: transposition table":
  test "depth-preferred replacement":
    var tt = initTable(256)
    let e = TTEntry(key: 42'u64, depth: 8, score: 111,
                    flag: exact, move: Move(fromSq: 1, toSq: 2))
    tt.put(e)
    check tt.get(42'u64).isSome()
    check tt.get(42'u64).get().score == 111
    check tt.get(298'u64).isNone()
    tt.put(TTEntry(key: 298'u64, depth: 4, score: 222))
    check tt.get(42'u64).isSome()
    tt.put(TTEntry(key: 298'u64, depth: 8, score: 333))
    check tt.get(298'u64).get().score == 333
    check tt.get(42'u64).isNone()
    tt.clear()
    check tt.get(298'u64).isNone()

suite "Nim search POC: Zig evaluation golden values":
  test "exact positional scores":
    check evaluate(initialBoard(), white, english) == 0
    var b: Board32
    b[rowColToSquare(2, 2)] = whitePawn
    b[rowColToSquare(4, 4)] = whitePawn
    b[rowColToSquare(6, 6)] = blackPawn
    check evaluate(b, white, english) == 152
    b = default(Board32)
    b[rowColToSquare(2, 2)] = whitePawn
    b[rowColToSquare(5, 7)] = blackPawn
    check evaluate(b, white, english) == 11
    b = default(Board32)
    b[rowColToSquare(6, 6)] = whitePawn
    check evaluate(b, white, english) == 202
    b = default(Board32)
    b[rowColToSquare(0, 0)] = whitePawn
    b[rowColToSquare(1, 1)] = whitePawn
    check evaluate(b, white, english) == 152
    b = default(Board32)
    b[rowColToSquare(4, 4)] = whiteKing
    check evaluate(b, white, spanish) == 544
    check evaluate(b, black, spanish) == -544

suite "Nim search POC: alpha-beta":
  test "forced capture from Zig fixture":
    var b: Board32
    b[rowColToSquare(2, 2)] = whitePawn
    b[rowColToSquare(3, 3)] = blackPawn
    let r = searchDepth(b, white, 3, english)
    check r.move.numCaptured == 1
    check r.move.fromSq == rowColToSquare(2, 2)

  test "deterministic search with a fresh TT":
    let b = initialBoard()
    let a = searchDepth(b, white, 3, english)
    let c = searchDepth(b, white, 3, english)
    check sameMove(a.move, c.move)
    check a.score == c.score
    check a.nodes > 0

  test "promotion and clock draw":
    var b: Board32
    b[rowColToSquare(6, 6)] = whitePawn
    let promo = searchDepth(b, white, 2, english)
    check squareToRowCol(promo.move.toSq).row == 7

    b = default(Board32)
    b[rowColToSquare(4, 4)] = whitePawn
    b[rowColToSquare(5, 5)] = whitePawn
    b[rowColToSquare(1, 1)] = blackPawn
    let draw = searchDepth(b, white, 3, english,
                           SearchState(halfmoveClock: 79))
    check draw.score == 0

  test "stalemate is scored zero rather than mate":
    var b: Board32
    b[rowColToSquare(2, 0)] = whitePawn
    b[rowColToSquare(0, 0)] = blackKing
    b[rowColToSquare(1, 1)] = blackPawn
    b[rowColToSquare(0, 2)] = blackPawn
    b[rowColToSquare(3, 1)] = blackPawn
    check searchDepth(b, white, 3, english).score == 0

  test "threefold repetition via history":
    var b: Board32
    b[rowColToSquare(4, 2)] = whiteKing
    b[rowColToSquare(4, 6)] = blackKing
    b[rowColToSquare(6, 6)] = blackPawn
    var child: Board32
    child[rowColToSquare(3, 1)] = whiteKing
    child[rowColToSquare(4, 6)] = blackKing
    child[rowColToSquare(6, 6)] = blackPawn
    let key = positionHash(child, black)
    let r = searchDepth(b, white, 3, english,
              SearchState(history: @[(key: key, count: 2)]))
    check r.score == 0
