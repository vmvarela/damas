//! Fixed-depth cross-language golden corpus for the Nim migration POC.
//! Build with Zig 0.17: zig build-exe -O ReleaseFast src/core/nim_compare.zig
//! Uses stderr (std.debug.print); compare.py combines stdout/stderr.
const std = @import("std");
const board = @import("board.zig");
const rules = @import("rules.zig");
const minimax = @import("engine/minimax.zig");

fn emit(name: []const u8, b: board.Board32, turn: board.Color, variant: rules.Variant, depth: u8, clock: u16) !void {
    const r = try minimax.searchDepth(b, turn, depth, std.heap.page_allocator, variant, .{ .halfmove_clock = clock });
    std.debug.print("{s}:{d}:{d}:{d}:{d}:{d}\n", .{ name, r.move.from, r.move.to, r.move.num_captured, r.score, r.nodes });
}

pub fn main(_: std.process.Init) !void {
    const initial = board.initialBoard();
    try emit("opening-english", initial, .white, .english, 3, 0);
    try emit("opening-spanish", initial, .white, .spanish, 3, 0);

    var forced = @as(board.Board32, @splat(.empty));
    forced[board.rowColToSquare(2, 2)] = .white_pawn;
    forced[board.rowColToSquare(3, 3)] = .black_pawn;
    forced[board.rowColToSquare(5, 5)] = .black_pawn;
    try emit("forced-capture", forced, .white, .english, 3, 0);

    var flying = @as(board.Board32, @splat(.empty));
    flying[board.rowColToSquare(4, 4)] = .white_king;
    flying[board.rowColToSquare(6, 6)] = .black_pawn;
    flying[board.rowColToSquare(0, 0)] = .black_king;
    try emit("flying-king", flying, .white, .spanish, 3, 0);

    var promotion = @as(board.Board32, @splat(.empty));
    promotion[board.rowColToSquare(6, 6)] = .white_pawn;
    try emit("promotion", promotion, .white, .english, 2, 0);

    var stalemate = @as(board.Board32, @splat(.empty));
    stalemate[board.rowColToSquare(2, 0)] = .white_pawn;
    stalemate[board.rowColToSquare(0, 0)] = .black_king;
    stalemate[board.rowColToSquare(1, 1)] = .black_pawn;
    stalemate[board.rowColToSquare(0, 2)] = .black_pawn;
    stalemate[board.rowColToSquare(3, 1)] = .black_pawn;
    try emit("stalemate", stalemate, .white, .english, 3, 0);

    var clock = @as(board.Board32, @splat(.empty));
    clock[board.rowColToSquare(4, 4)] = .white_pawn;
    clock[board.rowColToSquare(5, 5)] = .white_pawn;
    clock[board.rowColToSquare(1, 1)] = .black_pawn;
    try emit("draw-clock", clock, .white, .english, 3, 79);
}
