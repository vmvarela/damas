const std = @import("std");

pub const Color = enum(u8) { white, black };
pub const Variant = enum(u8) { english, spanish };
pub const Piece = enum(u8) { empty, white_pawn, white_king, black_pawn, black_king };
pub const Board = [32]Piece;
pub const empty: Board = @splat(.empty);

pub const Move = struct {
    from: u8,
    to: u8,
    captured: [12]u8 = @splat(0),
    count: u8 = 0,

    pub fn eql(a: Move, b: Move) bool {
        return a.from == b.from and a.to == b.to and
            std.mem.eql(u8, a.captured[0..a.count], b.captured[0..b.count]);
    }
};

pub const Moves = struct {
    items: [256]Move = undefined,
    len: usize = 0,

    pub fn add(self: *Moves, m: Move) void {
        if (self.len == self.items.len) return;
        self.items[self.len] = m;
        self.len += 1;
    }

    pub fn slice(self: *const Moves) []const Move {
        return self.items[0..self.len];
    }
};

pub fn square(r: u8, c: u8) u8 {
    return r * 4 + c / 2;
}

fn row(sq: u8) u8 {
    return sq / 4;
}

fn col(sq: u8) u8 {
    return sq % 4 * 2 + row(sq) % 2;
}

pub const initial: Board = blk: {
    var b = empty;
    @memset(b[0..12], .white_pawn);
    @memset(b[20..32], .black_pawn);
    break :blk b;
};

pub fn opposite(turn: Color) Color {
    return if (turn == .white) .black else .white;
}

pub fn king(p: Piece) bool {
    return p == .white_king or p == .black_king;
}

fn belongs(p: Piece, turn: Color) bool {
    return if (turn == .white) p == .white_pawn or p == .white_king else p == .black_pawn or p == .black_king;
}

pub fn hasPiece(b: Board, turn: Color) bool {
    for (b) |p| if (belongs(p, turn)) return true;
    return false;
}

pub fn ascii(b: Board) [64]u8 {
    var out: [64]u8 = @splat(' ');
    for (b, 0..) |p, i| {
        const sq: u8 = @intCast(i);
        out[row(sq) * 8 + col(sq)] = ".wWbB"[@backingInt(p)];
    }
    return out;
}

const off: u8 = 32;
const dirs = [4][2]i8{ .{ -1, -1 }, .{ -1, 1 }, .{ 1, -1 }, .{ 1, 1 } };
const rays: [32][4][7]u8 = blk: {
    @setEvalBranchQuota(10000);
    var g: [32][4][7]u8 = undefined;
    for (0..32) |i| {
        const sq: u8 = @intCast(i);
        for (dirs, 0..) |dir, d| {
            var r: i8 = @intCast(row(sq));
            var c: i8 = @intCast(col(sq));
            for (&g[i][d]) |*to| {
                r += dir[0];
                c += dir[1];
                to.* = if (r >= 0 and r < 8 and c >= 0 and c < 8)
                    square(@intCast(r), @intCast(c))
                else
                    off;
            }
        }
    }
    break :blk g;
};

fn pieceRays(p: Piece, sq: u8) []const [7]u8 {
    return switch (p) {
        .white_pawn => rays[sq][2..4],
        .black_pawn => rays[sq][0..2],
        else => &rays[sq],
    };
}

fn flying(p: Piece, variant: Variant) bool {
    return variant == .spanish and king(p);
}

pub fn promoted(p: Piece, to: u8) Piece {
    if (p == .white_pawn and row(to) == 7) return .white_king;
    if (p == .black_pawn and row(to) == 0) return .black_king;
    return p;
}

pub fn apply(b: Board, m: Move) Board {
    var child = b;
    child[m.from] = .empty;
    child[m.to] = promoted(b[m.from], m.to);
    for (m.captured[0..m.count]) |sq| child[sq] = .empty;
    return child;
}

fn bit(sq: u8) u32 {
    return @as(u32, 1) << @intCast(sq);
}

fn captures(b: Board, turn: Color, variant: Variant, m: Move, visited: u32, moves: *Moves) void {
    const p = b[m.from];
    if (m.count > 0 and promoted(p, m.to) != p) {
        moves.add(m);
        return;
    }
    var made = false;
    const flies = flying(p, variant);
    for (pieceRays(p, m.to)) |ray| {
        var n: usize = 0;
        if (flies) {
            while (n < ray.len and ray[n] != off and (ray[n] == m.from or b[ray[n]] == .empty)) : (n += 1) {}
        }
        if (n >= ray.len - 1) continue;
        const enemy = ray[n];
        if (enemy == off or !belongs(b[enemy], opposite(turn))) continue;
        for (ray[n + 1 ..]) |to| {
            if (to == off or b[to] != .empty) break;
            if (visited & bit(to) == 0) {
                var child = b;
                child[enemy] = .empty;
                var chain = m;
                chain.to = to;
                chain.captured[chain.count] = enemy;
                chain.count += 1;
                captures(child, turn, variant, chain, visited | bit(to), moves);
                made = true;
            }
            if (!flies) break;
        }
    }
    if (!made and m.count > 0) moves.add(m);
}

fn capturePriority(b: Board, m: Move) u32 {
    var score: u32 = @as(u32, m.count) * 16;
    for (m.captured[0..m.count]) |sq| score += @intFromBool(king(b[sq]));
    return score;
}

fn contains(moves: []const Move, m: Move) bool {
    for (moves) |old| if (old.eql(m)) return true;
    return false;
}

fn filterCaptures(b: Board, moves: *Moves) void {
    var best: u32 = 0;
    for (moves.slice()) |m| best = @max(best, capturePriority(b, m));
    var n: usize = 0;
    for (moves.slice()) |m| {
        if (capturePriority(b, m) != best or contains(moves.items[0..n], m)) continue;
        moves.items[n] = m;
        n += 1;
    }
    moves.len = n;
}

fn quietRay(b: Board, p: Piece, variant: Variant, ray: *const [7]u8) []const u8 {
    var n: usize = 0;
    const cap: usize = if (flying(p, variant)) ray.len else 1;
    while (n < cap and ray[n] != off and b[ray[n]] == .empty) : (n += 1) {}
    return ray[0..n];
}

pub fn legalMoves(b: Board, turn: Color, variant: Variant) Moves {
    var moves: Moves = .{};
    for (b, 0..) |p, i| {
        if (!belongs(p, turn)) continue;
        const sq: u8 = @intCast(i);
        captures(b, turn, variant, .{ .from = sq, .to = sq }, bit(sq), &moves);
    }
    if (variant == .spanish) filterCaptures(b, &moves);
    if (moves.len > 0) return moves;
    for (b, 0..) |p, i| {
        if (!belongs(p, turn)) continue;
        const sq: u8 = @intCast(i);
        for (pieceRays(p, sq)) |*ray| {
            for (quietRay(b, p, variant, ray)) |to| moves.add(.{ .from = sq, .to = to });
        }
    }
    return moves;
}

pub fn isLegal(b: Board, turn: Color, variant: Variant, m: Move) bool {
    const moves = legalMoves(b, turn, variant);
    return contains(moves.slice(), m);
}

fn destinations(b: Board, p: Piece, sq: u8, variant: Variant) i32 {
    var n: i32 = 0;
    for (pieceRays(p, sq)) |*ray| n += @intCast(quietRay(b, p, variant, ray).len);
    return n;
}

fn canCapture(b: Board, p: Piece, sq: u8, enemy: Color) bool {
    for (pieceRays(p, sq)) |ray| {
        if (ray[1] != off and belongs(b[ray[0]], enemy) and b[ray[1]] == .empty) return true;
    }
    return false;
}

pub fn evaluate(b: Board, turn: Color, variant: Variant) i32 {
    var score: i32 = 0;
    for (b, 0..) |p, i| {
        if (p == .empty) continue;
        const sq: u8 = @intCast(i);
        const white = belongs(p, .white);
        const mobility = destinations(b, p, sq, variant);
        const center = col(sq) == 3 or col(sq) == 4;
        var value: i32 = if (variant == .english) 300 else 500;
        if (king(p)) {
            value += 3 * mobility + if (center) @as(i32, 5) else 0;
        } else {
            const advance: i32 = if (white) row(sq) else 7 - row(sq);
            value = 100 + 10 * advance + mobility;
            if (advance == 6 and mobility > 0) value += 40;
            if (col(sq) == 0 or col(sq) == 7) {
                value -= 10;
                if (mobility == 0 and !canCapture(b, p, sq, if (white) .black else .white)) value -= 50;
            }
        }
        score += if (belongs(p, turn)) value else -value;
    }
    return score;
}
