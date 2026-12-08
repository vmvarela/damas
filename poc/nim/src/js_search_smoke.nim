## Verify actual minimax (not just rules) executes in the JS backend.
import board, rules, minimax

when isMainModule:
  let r = searchDepth(initialBoard(), white, 2, english)
  doAssert r.depth == 2
  doAssert r.nodes > 0
  echo "Nim JavaScript minimax smoke OK"
