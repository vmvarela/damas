const std = @import("std");
const r = @import("rules.zig");
const s = @import("search.zig");

pub const Position = struct { name: []const u8, board: r.Board, variant: r.Variant, depth: u8, clock: u16 = 0 };
const alloc = std.heap.page_allocator;

fn position(entries: []const struct { u8, u8, r.Piece }) r.Board {
    var b = r.empty;
    for (entries) |e| b[r.square(e[0], e[1])] = e[2];
    return b;
}

pub const forced = position(&.{ .{ 2, 2, .white_pawn }, .{ 3, 3, .black_pawn }, .{ 5, 5, .black_pawn } });
pub const flying = position(&.{ .{ 4, 4, .white_king }, .{ 6, 6, .black_pawn }, .{ 0, 0, .black_king } });
pub const corpus = [_]Position{
    .{ .name = "opening-english", .board = r.initial, .variant = .english, .depth = 3 },
    .{ .name = "opening-spanish", .board = r.initial, .variant = .spanish, .depth = 3 },
    .{ .name = "forced-capture", .board = forced, .variant = .english, .depth = 3 },
    .{ .name = "flying-king", .board = flying, .variant = .spanish, .depth = 3 },
    .{ .name = "promotion", .board = position(&.{.{ 6, 6, .white_pawn }}), .variant = .english, .depth = 2 },
    .{ .name = "stalemate", .board = position(&.{ .{ 2, 0, .white_pawn }, .{ 0, 0, .black_king }, .{ 1, 1, .black_pawn }, .{ 0, 2, .black_pawn }, .{ 3, 1, .black_pawn } }), .variant = .english, .depth = 3 },
    .{ .name = "draw-clock", .board = position(&.{ .{ 4, 4, .white_pawn }, .{ 5, 5, .white_pawn }, .{ 1, 1, .black_pawn } }), .variant = .english, .depth = 3, .clock = 79 },
};

pub fn benchmark(rounds: usize) !u64 {
    var nodes: u64 = 0;
    for (0..rounds) |_| {
        nodes += (try s.search(r.initial, .white, 5, .english, .{}, alloc)).nodes;
        nodes += (try s.search(r.initial, .white, 5, .spanish, .{}, alloc)).nodes;
        nodes += (try s.search(flying, .white, 5, .spanish, .{}, alloc)).nodes;
    }
    return nodes;
}

pub fn main(init: std.process.Init) !void {
    var args = try std.process.Args.Iterator.initAllocator(init.minimal.args, alloc);
    defer args.deinit();
    _ = args.next();
    if (args.next()) |arg| {
        if (!std.mem.eql(u8, arg, "--bench")) return error.InvalidArguments;
        const rounds = try std.fmt.parseUnsigned(usize, args.next() orelse "30", 10);
        if (rounds == 0 or rounds > 10000) return error.InvalidRounds;
        std.debug.print("BENCH:{d}\n", .{try benchmark(rounds)});
        return;
    }
    for (corpus) |p| {
        const result = try s.search(p.board, .white, p.depth, p.variant, .{ .clock = p.clock }, alloc);
        std.debug.print("{s}:{d}:{d}:{d}:{d}:{d}\n", .{ p.name, result.chosen.from, result.chosen.to, result.chosen.count, result.score, result.nodes });
    }
}
