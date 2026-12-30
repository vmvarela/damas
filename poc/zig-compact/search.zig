const std = @import("std");
const rules = @import("rules.zig");
const Board = rules.Board;
const Color = rules.Color;
const Variant = rules.Variant;
const Move = rules.Move;
const Moves = rules.Moves;

const Keys = struct { pieces: [32][5]u64, turn: u64 };
const keys: Keys = blk: {
    @setEvalBranchQuota(100_000);
    var prng = std.Random.DefaultPrng.init(0x9E3779B97F4A7C15);
    const rand = prng.random();
    var pieces: [32][5]u64 = undefined;
    for (&pieces) |*row| for (row) |*p| {
        p.* = rand.int(u64);
    };
    break :blk .{ .pieces = pieces, .turn = rand.int(u64) };
};

fn pieceKey(sq: u8, p: rules.Piece) u64 {
    return keys.pieces[sq][@backingInt(p)];
}

pub fn hash(b: Board, turn: Color) u64 {
    var h: u64 = if (turn == .black) keys.turn else 0;
    for (b, 0..) |p, sq| {
        if (p != .empty) h ^= pieceKey(@intCast(sq), p);
    }
    return if (h == 0) 1 else h;
}

pub fn updateHash(b: Board, m: Move, parent: u64) u64 {
    var h = parent ^ keys.turn ^ pieceKey(m.from, b[m.from]) ^ pieceKey(m.to, rules.promoted(b[m.from], m.to));
    for (m.captured[0..m.count]) |sq| h ^= pieceKey(sq, b[sq]);
    return if (h == 0) 1 else h;
}

const mate = 100_000;
const inf = std.math.maxInt(i32);
const max_depth = 24;
const table_size = 1 << 16;
const Bound = enum(u8) { exact, lower, upper };

const Entry = struct {
    key: u64 = 0,
    depth: u8 = 0,
    score: i32 = 0,
    bound: Bound = .exact,
    move: Move = .{ .from = 0, .to = 0 },
};

pub const History = std.AutoHashMap(u64, u8);
pub const State = struct { clock: u16 = 0, history: ?*const History = null };
pub const Result = struct { chosen: Move, score: i32, depth: u8, nodes: u64 };
const Context = struct {
    variant: Variant,
    table: []Entry,
    path: [max_depth + 2]u64 = undefined,
    history: ?*const History,
    nodes: u64 = 0,
};

const Node = struct { depth: u8, ply: u8 = 0, clock: u16, base: u8 = 1, key: u64 };

fn priority(m: Move, b: Board, hint: ?Move) i32 {
    if (hint) |h| {
        if (h.from == m.from and h.to == m.to and h.count == m.count) return 1_000_000;
    }
    if (m.count == 0) return 0;
    const victim: i32 = if (rules.king(b[m.captured[0]])) 300 else 100;
    const attacker: i32 = if (rules.king(b[m.from])) 300 else 100;
    return 10 * victim - attacker;
}

fn order(moves: *Moves, b: Board, hint: ?Move) void {
    for (1..moves.len) |i| {
        const m = moves.items[i];
        const p = priority(m, b, hint);
        var j = i;
        while (j > 0 and priority(moves.items[j - 1], b, hint) < p) : (j -= 1) moves.items[j] = moves.items[j - 1];
        moves.items[j] = m;
    }
}

fn ttScore(score: i32, ply: u8, storing: bool) i32 {
    const offset: i32 = if (storing) ply else -@as(i32, ply);
    if (score >= mate - 1024) return score + offset;
    if (score <= -mate + 1024) return score - offset;
    return score;
}

fn repeatCount(ctx: *const Context, key: u64, node: Node) u32 {
    var n: u32 = if (ctx.history) |h| h.get(key) orelse 0 else 0;
    for (ctx.path[node.base .. node.ply + 1]) |k| n += @intFromBool(k == key);
    return n;
}

fn childScore(ctx: *Context, b: Board, turn: Color, m: Move, node: Node, alpha: i32, beta: i32) i32 {
    const child = rules.apply(b, m);
    const key = updateHash(b, m, node.key);
    const irreversible = m.count > 0 or (rules.king(child[m.to]) and !rules.king(b[m.from]));
    const clock: u16 = if (irreversible) 0 else node.clock +| 1;
    if (clock >= 80 or (!irreversible and repeatCount(ctx, key, node) >= 2)) return 0;
    const ply = node.ply + 1;
    ctx.path[ply] = key;
    return -negamax(ctx, child, rules.opposite(turn), .{
        .depth = node.depth - 1,
        .ply = ply,
        .clock = clock,
        .base = if (irreversible) ply else node.base,
        .key = key,
    }, -beta, -alpha);
}

fn negamax(ctx: *Context, b: Board, turn: Color, node: Node, alpha_in: i32, beta_in: i32) i32 {
    ctx.nodes += 1;
    var moves = rules.legalMoves(b, turn, ctx.variant);
    if (moves.len == 0) return if (rules.hasPiece(b, turn)) 0 else -mate + @as(i32, node.ply);
    if (node.depth == 0) return rules.evaluate(b, turn, ctx.variant);
    var alpha = alpha_in;
    var beta = beta_in;
    const slot = &ctx.table[@intCast(node.key & (table_size - 1))];
    const cached = slot.*;
    const hit = cached.key == node.key;
    if (hit and cached.depth >= node.depth) {
        const score = ttScore(cached.score, node.ply, false);
        switch (cached.bound) {
            .exact => return score,
            .lower => alpha = @max(alpha, score),
            .upper => beta = @min(beta, score),
        }
        if (alpha >= beta) return score;
    }
    order(&moves, b, if (hit) cached.move else null);
    const best = choose(ctx, b, turn, node, moves.slice(), alpha, beta);
    const bound: Bound = if (best.score >= beta) .lower else if (best.score > alpha_in) .exact else .upper;
    if (slot.key == 0 or node.depth >= slot.depth) slot.* = .{
        .key = node.key,
        .depth = node.depth,
        .score = ttScore(best.score, node.ply, true),
        .bound = bound,
        .move = best.move,
    };
    return best.score;
}

const Choice = struct { move: Move, score: i32 };

fn choose(ctx: *Context, b: Board, turn: Color, node: Node, moves: []const Move, alpha_in: i32, beta: i32) Choice {
    var best: Choice = .{ .move = moves[0], .score = -inf };
    var alpha = alpha_in;
    for (moves) |m| {
        const score = childScore(ctx, b, turn, m, node, alpha, beta);
        if (score > best.score) best = .{ .move = m, .score = score };
        alpha = @max(alpha, score);
        if (alpha >= beta) break;
    }
    return best;
}

pub fn search(b: Board, turn: Color, depth_in: u8, variant: Variant, state: State, allocator: std.mem.Allocator) !Result {
    const depth = std.math.clamp(depth_in, 1, max_depth);
    const moves = rules.legalMoves(b, turn, variant);
    if (moves.len == 0) return error.NoMoves;
    const table = try allocator.alloc(Entry, table_size);
    defer allocator.free(table);
    @memset(table, .{});
    var ctx: Context = .{ .variant = variant, .table = table, .history = state.history };
    const node: Node = .{ .depth = depth, .clock = state.clock, .key = hash(b, turn) };
    const best = choose(&ctx, b, turn, node, moves.slice(), -inf, inf);
    return .{ .chosen = best.move, .score = best.score, .depth = depth, .nodes = ctx.nodes };
}
