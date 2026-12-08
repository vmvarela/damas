package core

// A direct-mapped table with depth-preferred replacement, like Zig's engine.
type TTFlag uint8

const (
	Exact TTFlag = iota
	LowerBound
	UpperBound
)

type ttEntry struct {
	Key   uint64 // zero denotes an empty entry
	Depth int
	Score int
	Flag  TTFlag
	Move  Move
}

type transpositionTable struct{ entries []ttEntry }

func newTable(size int) transpositionTable {
	if size <= 0 || size&(size-1) != 0 {
		panic("transposition table size must be a power of two")
	}
	return transpositionTable{entries: make([]ttEntry, size)}
}

func (tt *transpositionTable) slot(key uint64) int {
	return int(key & uint64(len(tt.entries)-1))
}

func (tt *transpositionTable) Get(key uint64) (ttEntry, bool) {
	if key == 0 {
		return ttEntry{}, false
	}
	entry := tt.entries[tt.slot(key)]
	return entry, entry.Key == key
}

func (tt *transpositionTable) Put(entry ttEntry) {
	idx := tt.slot(entry.Key)
	if tt.entries[idx].Key == 0 || entry.Depth >= tt.entries[idx].Depth {
		tt.entries[idx] = entry
	}
}

func (tt *transpositionTable) Clear() {
	clear(tt.entries)
}
