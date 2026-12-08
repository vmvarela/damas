## Fixed-depth alpha-beta / negamax search port.
## Matches the Zig reference for evaluation, move ordering, repetition,
## 80-ply draw detection and mate-distance normalization.
## Time-limited iterative deepening is deliberately a separate milestone.

import std/options
import board, moves, rules, zobrist, transposition, evaluation

const
  MaxDepth* = 24
  MateScore = 100_000
  MateMargin = 1024
  NegativeInfinity = -2_147_483_647
  PositiveInfinity = 2_147_483_647

type
  HistoryEntry* = tuple[key: uint64, count: int]

  SearchState* = object
    halfmoveClock*: int
    history*: seq[HistoryEntry]

  SearchResult* = object
    move*: Move
    score*: int
    depth*: int
    nodes*: int

  SearchContext = object
    tt: TranspositionTable
    variant: Variant
    nodes: int
    path: array[MaxDepth + 2, uint64]
    history: seq[HistoryEntry]

func pieceValue(piece: Piece): int =
  case piece
  of whitePawn, blackPawn: 100
  of whiteKing, blackKing: 300
  of empty: 0

func movePriority(m: Move, b: Board32, ttMove: Option[Move]): int =
  if ttMove.isSome():
    let suggested = ttMove.get()
    if suggested.fromSq == m.fromSq and suggested.toSq == m.toSq and
       suggested.numCaptured == m.numCaptured:
      return 1_000_000
  if m.numCaptured > 0:
    return pieceValue(b[m.captured[0]]) * 10 - pieceValue(b[m.fromSq])

proc orderMoves(moves: var MoveList, board: Board32, ttMove: Option[Move]) =
  ## Stable descending insertion sort avoids a sort-library dependency.
  ## Ties preserve the order from rules.generateMoves.
  for i in 1..<moves.len:
    let m = moves.items[i]
    let priority = movePriority(m, board, ttMove)
    var j = i
    while j > 0 and movePriority(moves.items[j - 1], board, ttMove) < priority:
      moves.items[j] = moves.items[j - 1]
      dec j
    moves.items[j] = m

func toTTScore(score, ply: int): int =
  if score >= MateScore - MateMargin: score + ply
  elif score <= -MateScore + MateMargin: score - ply
  else: score

func fromTTScore(score, ply: int): int =
  if score >= MateScore - MateMargin: score - ply
  elif score <= -MateScore + MateMargin: score + ply
  else: score

func hasAnyPiece(board: Board32, color: Color): bool =
  for p in board:
    let c = pieceColor(p)
    if c.isSome() and c.get() == color:
      return true

func repeatCount(ctx: SearchContext, key: uint64, ply, repBase: int): int =
  for record in ctx.history:
    if record.key == key:
      result += record.count
  for i in repBase..ply:
    if ctx.path[i] == key:
      inc result

proc negamax(
    board: Board32, turn: Color, depth, alphaInput, betaInput,
    ply, clock, repBase: int, key: uint64,
    ctx: var SearchContext
  ): int

proc childScore(
    board: Board32, turn: Color, m: Move, depth, alpha, beta,
    ply, clock, repBase: int, parentKey: uint64,
    ctx: var SearchContext
  ): int =
  var child = board
  applyMove(child, m)
  let childKey = updateHash(board, m, parentKey)
  let promoted = isKing(child[m.toSq]) and not isKing(board[m.fromSq])
  let irreversible = m.numCaptured > 0 or promoted
  let nextClock = if irreversible: 0 else: min(65_535, clock + 1)

  if nextClock >= 80:
    return 0
  if not irreversible and repeatCount(ctx, childKey, ply, repBase) >= 2:
    return 0

  ctx.path[ply + 1] = childKey
  let nextBase = if irreversible: ply + 1 else: repBase
  -negamax(child, opponent(turn), depth - 1, -beta, -alpha,
           ply + 1, nextClock, nextBase, childKey, ctx)

proc negamax(
    board: Board32, turn: Color, depth, alphaInput, betaInput,
    ply, clock, repBase: int, key: uint64,
    ctx: var SearchContext
  ): int =
  inc ctx.nodes
  var legal: MoveList
  generateMoves(board, turn, legal, ctx.variant)
  if legal.len == 0:
    return if hasAnyPiece(board, turn): 0 else: -MateScore + ply
  if depth == 0:
    return evaluate(board, turn, ctx.variant)

  var alpha = alphaInput
  var beta = betaInput
  let ttEntry = ctx.tt.get(key)
  if ttEntry.isSome():
    let entry = ttEntry.get()
    let cached = fromTTScore(entry.score, ply)
    if entry.depth >= depth:
      case entry.flag
      of exact: return cached
      of lowerBound: alpha = max(alpha, cached)
      of upperBound: beta = min(beta, cached)
      if alpha >= beta:
        return cached

  let suggestion = if ttEntry.isSome(): some(ttEntry.get().move)
                   else: none(Move)
  orderMoves(legal, board, suggestion)

  var best = NegativeInfinity
  var chosen: Move
  var found = false
  for i in 0..<legal.len:
    let m = legal.items[i]
    let score = childScore(board, turn, m, depth, alpha, beta,
                           ply, clock, repBase, key, ctx)
    if score > best:
      best = score
      chosen = m
      found = true
    if score > alpha:
      alpha = score
    if alpha >= beta:
      break

  var flag = upperBound
  if best > alphaInput:
    flag = exact
  if alpha >= beta:
    flag = lowerBound
  if found:
    ctx.tt.put(TTEntry(key: key, depth: depth,
                       score: toTTScore(best, ply),
                       flag: flag, move: chosen))
  best

proc searchDepth*(
    board: Board32, turn: Color, requestedDepth: int,
    variant: Variant, state = SearchState()
  ): SearchResult =
  let depth = min(MaxDepth, max(1, requestedDepth))
  var legal: MoveList
  generateMoves(board, turn, legal, variant)
  if legal.len == 0:
    raise newException(ValueError, "No legal moves")

  var ctx = SearchContext(
    tt: initTable(), variant: variant, history: state.history
  )
  let rootKey = positionHash(board, turn)
  var alpha = NegativeInfinity
  let beta = PositiveInfinity
  var best = NegativeInfinity
  var chosen = legal.items[0]

  for i in 0..<legal.len:
    let m = legal.items[i]
    let score = childScore(board, turn, m, depth, alpha, beta, 0,
                           state.halfmoveClock, 1, rootKey, ctx)
    if score > best:
      best = score
      chosen = m
    if score > alpha:
      alpha = score

  SearchResult(move: chosen, score: best, depth: depth, nodes: ctx.nodes)
