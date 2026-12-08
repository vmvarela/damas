## Deterministic 64-bit Zobrist hashing for the Nim search POC.
##
## Note: the reference Zig engine uses std.Random.DefaultPrng (Xoshiro)
## to construct its keys. This POC uses SplitMix64 for independent stable
## keys: hashes need not match across implementations, but positions,
## incremental updates and search outcomes must.
import board, moves

type ZobristKeys = object
  pieces: array[32, array[5, uint64]]
  turn: uint64

func splitmixNext(seed: var uint64): uint64 =
  seed = seed +% 0x9E3779B97F4A7C15'u64
  var x = seed
  x = (x xor (x shr 30)) *% 0xBF58476D1CE4E5B9'u64
  x = (x xor (x shr 27)) *% 0x94D049BB133111EB'u64
  x xor (x shr 31)

func initKeys(): ZobristKeys =
  var seed = 0x9E3779B97F4A7C15'u64
  for sq in 0..<32:
    for piece in 0..<5:
      result.pieces[sq][piece] = splitmixNext(seed)
  result.turn = splitmixNext(seed)

let Keys = initKeys()

func positionHash*(board: Board32, turn: Color): uint64 =
  var h = 0'u64
  for sq, piece in board:
    if piece != empty:
      h = h xor Keys.pieces[sq][ord(piece)]
  if turn == black:
    h = h xor Keys.turn
  if h == 0'u64: 1'u64 else: h

func updateHash*(before: Board32, m: Move, parentHash: uint64): uint64 =
  var h = parentHash xor Keys.turn
  let piece = before[m.fromSq]
  h = h xor Keys.pieces[m.fromSq][ord(piece)]
  var finalPiece = piece
  let row = squareToRowCol(m.toSq).row
  if piece == whitePawn and row == 7:
    finalPiece = whiteKing
  elif piece == blackPawn and row == 0:
    finalPiece = blackKing
  h = h xor Keys.pieces[m.toSq][ord(finalPiece)]
  for i in 0..<m.numCaptured:
    let sq = m.captured[i]
    h = h xor Keys.pieces[sq][ord(before[sq])]
  if h == 0'u64: 1'u64 else: h
