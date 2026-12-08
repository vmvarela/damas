// Command compare emits the same fixed-depth position corpus as Zig and Nim.
package main

import (
	"fmt"
	"os"
	"runtime"
	"time"
	"strconv"

	"github.com/vmvarela/damas/poc/go/core"
)

type position struct {
	name    string
	board   core.Board
	turn    core.Color
	variant core.Variant
	depth   int
	clock   int
}

func corpus() []position {
	// All seven fixture boards mirror poc/nim/src/compare.nim and
	// src/core/nim_compare.zig.
	initial := core.InitialBoard()
	var forced core.Board
	forced[core.RowColToSquare(2, 2)] = core.WhitePawn
	forced[core.RowColToSquare(3, 3)] = core.BlackPawn
	forced[core.RowColToSquare(5, 5)] = core.BlackPawn

	var flying core.Board
	flying[core.RowColToSquare(4, 4)] = core.WhiteKing
	flying[core.RowColToSquare(6, 6)] = core.BlackPawn
	flying[core.RowColToSquare(0, 0)] = core.BlackKing

	var promotion core.Board
	promotion[core.RowColToSquare(6, 6)] = core.WhitePawn

	var stalemate core.Board
	stalemate[core.RowColToSquare(2, 0)] = core.WhitePawn
	stalemate[core.RowColToSquare(0, 0)] = core.BlackKing
	stalemate[core.RowColToSquare(1, 1)] = core.BlackPawn
	stalemate[core.RowColToSquare(0, 2)] = core.BlackPawn
	stalemate[core.RowColToSquare(3, 1)] = core.BlackPawn

	var clock core.Board
	clock[core.RowColToSquare(4, 4)] = core.WhitePawn
	clock[core.RowColToSquare(5, 5)] = core.WhitePawn
	clock[core.RowColToSquare(1, 1)] = core.BlackPawn

	return []position{
		{"opening-english", initial, core.White, core.English, 3, 0},
		{"opening-spanish", initial, core.White, core.Spanish, 3, 0},
		{"forced-capture", forced, core.White, core.English, 3, 0},
		{"flying-king", flying, core.White, core.Spanish, 3, 0},
		{"promotion", promotion, core.White, core.English, 2, 0},
		{"stalemate", stalemate, core.White, core.English, 3, 0},
		{"draw-clock", clock, core.White, core.English, 3, 79},
	}
}

func runCorpus() error {
	for _, p := range corpus() {
		r, err := core.SearchDepth(p.board, p.turn, p.depth, p.variant,
			core.SearchState{HalfmoveClock: p.clock})
		if err != nil {
			return fmt.Errorf("%s: %w", p.name, err)
		}
		fmt.Printf("%s:%d:%d:%d:%d:%d\n", p.name,
			r.Move.From, r.Move.To, r.Move.NumCaptured, r.Score, r.Nodes)
	}
	return nil
}

// bench uses the same fixed-depth positions and iteration count as the
// Zig/Nim comparators. It emits only the total number of explored nodes.
// The Python runner measures elapsed wall time and repeats the whole process.
func bench(rounds int) error {
	initial := core.InitialBoard()
	var flying core.Board
	flying[core.RowColToSquare(4, 4)] = core.WhiteKing
	flying[core.RowColToSquare(6, 6)] = core.BlackPawn
	flying[core.RowColToSquare(0, 0)] = core.BlackKing

	workload := []position{
		{"initial-e", initial, core.White, core.English, 5, 0},
		{"initial-s", initial, core.White, core.Spanish, 5, 0},
		{"flying", flying, core.White, core.Spanish, 5, 0},
	}
	var total uint64
	for i := 0; i < rounds; i++ {
		for _, p := range workload {
			r, err := core.SearchDepth(p.board, p.turn, p.depth, p.variant,
				core.SearchState{})
			if err != nil {
				return err
			}
			total += r.Nodes
		}
	}
	fmt.Printf("BENCH:%d\n", total)
	return nil
}

func main() {
	var err error
	if len(os.Args) >= 2 && os.Args[1] == "--bench" {
		rounds := 30
		if len(os.Args) > 2 {
			rounds, err = strconv.Atoi(os.Args[2])
		}
		if err == nil && (rounds < 1 || rounds > 10000) {
			err = fmt.Errorf("rounds must be between 1 and 10000")
		}
		if err == nil {
			started := time.Now()
			err = bench(rounds)
			if runtime.GOOS == "js" && err == nil {
				fmt.Printf("INNER_MS:%.6f\n", float64(time.Since(started).Nanoseconds())/1e6)
			}
		}
	} else {
		err = runCorpus()
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
