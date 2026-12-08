## Direct-mapped, depth-preferred transposition table.
## Size must be a power of two, as in the Zig reference implementation.
import std/options
import moves

type
  TTFlag* = enum
    exact, lowerBound, upperBound

  TTEntry* = object
    key*: uint64 # zero means empty
    depth*: int
    score*: int
    flag*: TTFlag
    move*: Move

  TranspositionTable* = object
    entries: seq[TTEntry]

proc initTable*(size = 1 shl 16): TranspositionTable =
  assert size > 0 and (size and (size - 1)) == 0
  result.entries = newSeq[TTEntry](size)

func slot(tt: TranspositionTable, key: uint64): int =
  int(key and uint64(tt.entries.len - 1))

func get*(tt: TranspositionTable, key: uint64): Option[TTEntry] =
  if key == 0'u64:
    return none(TTEntry)
  let e = tt.entries[tt.slot(key)]
  if e.key == key: some(e) else: none(TTEntry)

proc put*(tt: var TranspositionTable, entry: TTEntry) =
  let i = tt.slot(entry.key)
  if tt.entries[i].key == 0'u64 or entry.depth >= tt.entries[i].depth:
    tt.entries[i] = entry

proc clear*(tt: var TranspositionTable) =
  for e in tt.entries.mitems:
    e = default(TTEntry)
