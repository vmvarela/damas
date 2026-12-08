## Golden-position corpus shared with the Zig comparison executable.
## Each line: name:origin:landing:captures:score:nodes
import std/[os, strutils]

# std/os.paramCount is not implemented by Nim's JavaScript backend.
# Use the host Node process argv for this POC CLI only.
when defined(js):
  proc argCount(): int {.importjs: "(process.argv.length - 2)".}
  proc argText(index: int): string {.importjs: "process.argv[# + 1]".}
else:
  proc argCount(): int = paramCount()
  proc argText(index: int): string = paramStr(index)

import board, rules, minimax

proc emitCase(name: string, b: Board32, turn: Color,
              variant: Variant, depth: int, clock = 0) =
  let res = searchDepth(b, turn, depth, variant,
                        SearchState(halfmoveClock: clock))
  echo name, ":", res.move.fromSq, ":", res.move.toSq, ":",
       res.move.numCaptured, ":", res.score, ":", res.nodes

proc runBench*(rounds: int) =
  let initial = initialBoard()
  var flying: Board32
  flying[rowColToSquare(4, 4)] = whiteKing
  flying[rowColToSquare(6, 6)] = blackPawn
  flying[rowColToSquare(0, 0)] = blackKing
  var total: uint64
  for _ in 0..<rounds:
    let a = searchDepth(initial, white, 5, english)
    let b = searchDepth(initial, white, 5, spanish)
    let c = searchDepth(flying, white, 5, spanish)
    total += uint64(a.nodes + b.nodes + c.nodes)
  echo "BENCH:", total

when isMainModule:
  if argCount() > 0 and argText(1) == "--bench":
    let rounds = if argCount() >= 2: parseInt(argText(2)) else: 30
    doAssert rounds >= 1 and rounds <= 10000
    runBench(rounds)
  else:
    let initial = initialBoard()
    emitCase("opening-english", initial, white, english, 3)
    emitCase("opening-spanish", initial, white, spanish, 3)

    var forced: Board32
    forced[rowColToSquare(2, 2)] = whitePawn
    forced[rowColToSquare(3, 3)] = blackPawn
    forced[rowColToSquare(5, 5)] = blackPawn
    emitCase("forced-capture", forced, white, english, 3)

    var flying: Board32
    flying[rowColToSquare(4, 4)] = whiteKing
    flying[rowColToSquare(6, 6)] = blackPawn
    flying[rowColToSquare(0, 0)] = blackKing
    emitCase("flying-king", flying, white, spanish, 3)

    var promotion: Board32
    promotion[rowColToSquare(6, 6)] = whitePawn
    emitCase("promotion", promotion, white, english, 2)

    var stalemate: Board32
    stalemate[rowColToSquare(2, 0)] = whitePawn
    stalemate[rowColToSquare(0, 0)] = blackKing
    stalemate[rowColToSquare(1, 1)] = blackPawn
    stalemate[rowColToSquare(0, 2)] = blackPawn
    stalemate[rowColToSquare(3, 1)] = blackPawn
    emitCase("stalemate", stalemate, white, english, 3)

    var clock: Board32
    clock[rowColToSquare(4, 4)] = whitePawn
    clock[rowColToSquare(5, 5)] = whitePawn
    clock[rowColToSquare(1, 1)] = blackPawn
    emitCase("draw-clock", clock, white, english, 3, 79)
