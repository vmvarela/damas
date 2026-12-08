## Complete moves, including ordered multi-capture chains.
## Keep a bounded move list to match the Zig engine's 256-move limit.
## This is a semantic port, not a byte-compatible C ABI.

type
  Move* = object
    fromSq*, toSq*: int
    captured*: array[12, int]
    numCaptured*: int

  MoveList* = object
    items*: array[256, Move]
    len*: int

proc add*(moves: var MoveList, m: Move): bool =
  if moves.len >= moves.items.len:
    return false
  moves.items[moves.len] = m
  inc moves.len
  true

proc clear*(moves: var MoveList) =
  moves.len = 0

func isCapture*(m: Move): bool =
  m.numCaptured > 0

func sameMove*(a, b: Move): bool =
  if a.fromSq != b.fromSq or a.toSq != b.toSq or
     a.numCaptured != b.numCaptured:
    return false
  for i in 0..<a.numCaptured:
    if a.captured[i] != b.captured[i]:
      return false
  true
