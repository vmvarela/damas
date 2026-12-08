## Browser-backend feasibility gate: the same pure rules module compiles
## to JavaScript, and its opening-position behavior remains intact.
import board, moves, rules

when isMainModule:
  let b = initialBoard()
  var list: MoveList
  generateMoves(b, white, list, english)
  doAssert list.len == 7
  generateMoves(b, white, list, spanish)
  doAssert list.len == 7
  echo "Nim JavaScript rules smoke OK"
