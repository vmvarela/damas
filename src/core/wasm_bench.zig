//! Fixed-depth engine benchmark compiled to wasm32-freestanding.
//! References the *same* Zig core modules as the production damas.wasm.
 //!
//! This is a benchmark-only ABI (not the JSON protocol ABI in wasm_api.zig).
//! Runtime: import env.dz_now_ms() as f64 for timer.zig even though the
//! benchmark requests depth-limited searches with no time deadline.
const std = @import("std");
const board = @import("board.zig");
const rules = @import("rules.zig");
const minimax = @import("engine/minimax.zig");

const Scenario = struct {
    board: board.Board32,
    turn: board.Color = .white,
    variant: rules.Variant = .english,
    depth: u8 = 3,
    clock: u16 = 0,
};

fn square(row: u8, col: u8) u8 {
    return board.rowColToSquare(row, col);
}

fn scenario(idx: u32) Scenario {
    var b: board.Board32 = @splat(.empty);
    switch (idx) {
        0 => return .{ .board = board.initialBoard() },
        1 => return .{ .board = board.initialBoard(), .variant = .spanish },
        2 => {
            b[square(2, 2)] = .white_pawn;
            b[square(3, 3)] = .black_pawn;
            b[square(5, 5)] = .black_pawn;
        },
        3 => {
            b[square(4, 4)] = .white_king;
            b[square(6, 6)] = .black_pawn;
            b[square(0, 0)] = .black_king;
            return .{ .board = b, .variant = .spanish };
        },
        4 => {
            b[square(6, 6)] = .white_pawn;
            return .{ .board = b, .depth = 2 };
        },
        5 => {
            b[square(2, 0)] = .white_pawn;
            b[square(0, 0)] = .black_king;
            b[square(1, 1)] = .black_pawn;
            b[square(0, 2)] = .black_pawn;
            b[square(3, 1)] = .black_pawn;
        },
        6 => {
            b[square(4, 4)] = .white_pawn;
            b[square(5, 5)] = .white_pawn;
            b[square(1, 1)] = .black_pawn;
            return .{ .board = b, .clock = 79 };
        },
        else => return .{ .board = b },
    }
    return .{ .board = b };
}

var last_nodes: u64 = 0;

/// Serialized result: bits 56..63 from, 48..55 to, 40..47 captures,
/// low 32 bits signed i32 score. Zero means search failure.
export fn db_case(idx: u32) u64 {
    if (idx >= 7) return 0;
    const c = scenario(idx);
    const result = minimax.searchDepth(
        c.board, c.turn, c.depth, std.heap.wasm_allocator,
        c.variant, .{ .halfmove_clock = c.clock },
    ) catch return 0;
    last_nodes = result.nodes;
    const score_bits: u32 = @bitCast(result.score);
    return (@as(u64, result.move.from) << 56) |
        (@as(u64, result.move.to) << 48) |
        (@as(u64, result.move.num_captured) << 40) |
        @as(u64, score_bits);
}

export fn db_last_nodes() u64 {
    return last_nodes;
}

/// Same fixed-depth workload as Zig/Nim/Go native benchmarks:
/// opening English, opening Spanish, one Spanish flying-king position,
/// all at depth 5. Returns total nodes explored; no IO or startup.
export fn db_bench(rounds: u32) u64 {
    if (rounds == 0 or rounds > 10_000) return 0;
    const opening = board.initialBoard();
    var flying: board.Board32 = @splat(.empty);
    flying[square(4, 4)] = .white_king;
    flying[square(6, 6)] = .black_pawn;
    flying[square(0, 0)] = .black_king;

    var total: u64 = 0;
    for (0..@as(usize, rounds)) |_| {
        const a = minimax.searchDepth(opening, .white, 5, std.heap.wasm_allocator, .english, .{}) catch return 0;
        const b = minimax.searchDepth(opening, .white, 5, std.heap.wasm_allocator, .spanish, .{}) catch return 0;
        const c = minimax.searchDepth(flying, .white, 5, std.heap.wasm_allocator, .spanish, .{}) catch return 0;
        total += a.nodes + b.nodes + c.nodes;
    }
    return total;
}
