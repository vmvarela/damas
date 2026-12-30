const std = @import("std");
const r = @import("rules.zig");
const s = @import("search.zig");
const main = @import("main.zig");
const old = @import("reference");
const expect = std.testing.expect;
const eq = std.testing.expectEqual;
const alloc = std.testing.allocator;

fn originalBoard(b: r.Board) old.board.Board32 {
    var result: old.board.Board32 = undefined;
    for (b, &result) |p, *q| q.* = @fromBackingInt(@intCast(@backingInt(p)));
    return result;
}

fn sameMove(a: r.Move, b: old.rules.Move) bool {
    return a.from == b.from and a.to == b.to and
        std.mem.eql(u8, a.captured[0..a.count], b.captured[0..b.num_captured]);
}

fn compareRules(b: r.Board, turn: r.Color, variant: r.Variant) !r.Moves {
    const original = originalBoard(b);
    const color: old.board.Color = @fromBackingInt(@intCast(@backingInt(turn)));
    const rule: old.rules.Variant = @fromBackingInt(@intCast(@backingInt(variant)));
    var expected: old.rules.MoveList = .{};
    old.rules.generateMoves(original, color, &expected, rule);
    const got = r.legalMoves(b, turn, variant);
    try eq(expected.len, got.len);
    try eq(old.board.boardToAscii(original), r.ascii(b));
    try eq(old.zobrist.hash(original, color), s.hash(b, turn));
    for (got.slice(), expected.slice()) |a, m| {
        try expect(sameMove(a, m));
        try expect(r.isLegal(b, turn, variant, a));
        var child = original;
        old.rules.applyMove(&child, m);
        const ours = r.apply(b, a);
        try eq(child, originalBoard(ours));
        try eq(old.zobrist.updateHash(original, m, old.zobrist.hash(original, color)), s.updateHash(b, a, s.hash(b, turn)));
        try eq(s.hash(ours, r.opposite(turn)), s.updateHash(b, a, s.hash(b, turn)));
    }
    return got;
}

fn compareSearch(b: r.Board, turn: r.Color, variant: r.Variant, depth: u8, state: s.State) !void {
    const a = s.search(b, turn, depth, variant, state, alloc);
    const expected = old.search.searchDepth(originalBoard(b), @fromBackingInt(@intCast(@backingInt(turn))), depth, alloc, @fromBackingInt(@intCast(@backingInt(variant))), .{ .halfmove_clock = state.clock, .history = state.history });
    if (expected) |e| {
        const got = try a;
        try expect(sameMove(got.chosen, e.move));
        try eq(e.score, got.score);
        try eq(e.depth, got.depth);
        try eq(e.nodes, got.nodes);
    } else |err| {
        try eq(error.NoMoves, err);
        try std.testing.expectError(error.NoMoves, a);
    }
}

test "seven exact fixtures and benchmark" {
    const expected = [7][5]i64{
        .{ 10, 13, 0, 31, 134 },   .{ 10, 13, 0, 31, 134 },  .{ 9, 27, 2, 99999, 1 },
        .{ 18, 31, 1, 99997, 13 }, .{ 27, 30, 0, 99999, 2 }, .{ 8, 17, 1, 0, 1 },
        .{ 18, 21, 0, 0, 0 },
    };
    for (main.corpus, expected) |p, e| {
        const got = try s.search(p.board, .white, p.depth, p.variant, .{ .clock = p.clock }, alloc);
        try eq(e, [5]i64{ got.chosen.from, got.chosen.to, got.chosen.count, got.score, @intCast(got.nodes) });
        _ = try compareRules(p.board, .white, p.variant);
        try compareSearch(p.board, .white, p.variant, p.depth, .{ .clock = p.clock });
    }
    try eq(@as(u64, 3573), try main.benchmark(1));
}

test "deterministic differential playouts, each move and child" {
    var prng = std.Random.DefaultPrng.init(42);
    const rng = prng.random();
    for ([_]r.Variant{ .english, .spanish }) |v| {
        var b = r.initial;
        var turn: r.Color = .white;
        for (0..256) |i| {
            const moves = try compareRules(b, turn, v);
            if (i % 8 == 0) try compareSearch(b, turn, v, 4, .{});
            if (moves.len == 0) {
                try compareSearch(b, turn, v, 1, .{});
                b = r.initial;
                turn = .white;
                continue;
            }
            b = r.apply(b, moves.items[rng.uintLessThan(usize, moves.len)]);
            turn = r.opposite(turn);
        }
    }
}

test "arbitrary valid-piece boards with flying kings and mixed sides" {
    var prng = std.Random.DefaultPrng.init(84);
    const rng = prng.random();
    for (0..128) |_| {
        var b = r.empty;
        for ([_]r.Color{ .white, .black }) |color| {
            var n: usize = 0;
            while (n < 6) {
                const sq = rng.uintLessThan(usize, 32);
                if (b[sq] != .empty) continue;
                b[sq] = switch (color) {
                    .white => if (sq >= 28 or rng.boolean()) .white_king else .white_pawn,
                    .black => if (sq < 4 or rng.boolean()) .black_king else .black_pawn,
                };
                n += 1;
            }
        }
        for ([_]r.Variant{ .english, .spanish }) |v| {
            for ([_]r.Color{ .white, .black }) |turn| _ = try compareRules(b, turn, v);
        }
    }
}

test "repetition and clock" {
    var b = r.empty;
    b[r.square(4, 2)] = .white_king;
    b[r.square(4, 6)] = .black_king;
    b[r.square(6, 6)] = .black_pawn;
    const moves = r.legalMoves(b, .white, .english);
    var history = s.History.init(alloc);
    defer history.deinit();
    try history.put(s.hash(r.apply(b, moves.items[0]), .black), 2);
    try compareSearch(b, .white, .english, 4, .{ .history = &history });
    try compareSearch(b, .white, .english, 4, .{ .clock = 79 });
}

test "bounded move list, active capture equality, no moves" {
    var moves: r.Moves = .{};
    var m: r.Move = .{ .from = 9, .to = 18, .count = 1 };
    m.captured[0] = 13;
    for (0..257) |_| moves.add(m);
    var copy = m;
    copy.captured[11] = 22;
    try eq(@as(usize, 256), moves.len);
    try expect(m.eql(copy));
    try compareSearch(r.empty, .white, .english, 1, .{});
}

test "evaluation golden scores" {
    var b = r.empty;
    b[r.square(2, 2)] = .white_pawn;
    b[r.square(4, 4)] = .white_pawn;
    b[r.square(6, 6)] = .black_pawn;
    try eq(@as(i32, 152), r.evaluate(b, .white, .english));
    try eq(@as(i32, -152), r.evaluate(b, .black, .english));
    b = r.empty;
    b[r.square(6, 6)] = .white_pawn;
    try eq(@as(i32, 202), r.evaluate(b, .white, .english));
    b = r.empty;
    b[r.square(4, 4)] = .white_king;
    try eq(@as(i32, 544), r.evaluate(b, .white, .spanish));
}
