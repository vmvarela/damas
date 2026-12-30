module search;

import rules;
import std.algorithm : any, min, max, clamp;
import std.typecons : Nullable;

struct Keys { ulong[5][32] pieces; ulong turn; }
immutable Keys keys = makeKeys();

@safe pure nothrow @nogc {

    ulong splitmix(ref ulong seed) {
        ulong x = seed += 0x9E3779B97F4A7C15UL;
        x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9UL;
        x = (x ^ (x >> 27)) * 0x94D049BB133111EBUL;
        return x ^ (x >> 31);
    }

    Keys makeKeys() {
        ulong seed = 0x9E3779B97F4A7C15UL;
        Keys result;
        foreach (ref row; result.pieces) foreach (ref p; row) p = splitmix(seed);
        result.turn = splitmix(seed);
        return result;
    }

    ulong hash(const ref Board b, Color turn) {
        ulong h = turn == Color.white ? 0 : keys.turn;
        foreach (sq, p; b) if (p != Piece.empty) h ^= keys.pieces[sq][p];
        return h ? h : 1;
    }

    ulong updateHash(const ref Board b, Move m, const ref Board child, ulong parent) {
        ulong h = parent ^ keys.turn ^ keys.pieces[m.from][b[m.from]] ^ keys.pieces[m.to][child[m.to]];
        foreach (sq; m.captured[0 .. m.count]) h ^= keys.pieces[sq][b[sq]];
        return h ? h : 1;
    }

    enum int mate = 100_000, inf = int.max;
    enum uint tableSize = 1 << 16;
    enum Bound : ubyte { exact, lower, upper }

    struct Entry {
        ulong key;
        ubyte depth;
        int score;
        Bound bound;
        Move move;
    }

    struct SearchState { ushort clock; const(ubyte[ulong]) history; }
    struct SearchResult { Move chosen; int score; ubyte depth; ulong nodes; }

    private struct Context {
        Variant variant;
        Entry[] table;
        ulong[26] path;
        const(ubyte[ulong]) history;
        ulong nodes;
    }

    private struct Node {
        ubyte depth, ply;
        ushort clock;
        ubyte base;
        ulong key;
    }

    private int priority(Move m, const ref Board b, Nullable!Move hint) {
        if (!hint.isNull && hint.get.from == m.from && hint.get.to == m.to && hint.get.count == m.count)
            return 1_000_000;
        if (!m.count) return 0;
        int victim = king(b[m.captured[0]]) ? 300 : 100;
        int attacker = king(b[m.from]) ? 300 : 100;
        return 10 * victim - attacker;
    }

    private void order(ref MoveList moves, const ref Board b, Nullable!Move hint) {
        foreach (i; 1 .. moves.length) {
            auto m = moves.items[i];
            int p = priority(m, b, hint);
            auto j = i;
            while (j > 0 && priority(moves.items[j - 1], b, hint) < p) {
                moves.items[j] = moves.items[j - 1];
                --j;
            }
            moves.items[j] = m;
        }
    }

    private int ttScore(int score, ubyte ply, bool storing) {
        int offset = storing ? ply : -cast(int)ply;
        if (score >= mate - 1024) return score + offset;
        if (score <= -mate + 1024) return score - offset;
        return score;
    }

    private ulong repeatCount(const ref Context ctx, ulong key, Node node) {
        auto prior = key in ctx.history;
        ulong count = prior ? *prior : 0;
        foreach (h; ctx.path[node.base .. node.ply + 1]) if (h == key) ++count;
        return count;
    }

    private int childScore(ref Context ctx, const ref Board b, Color turn, Move m, Node node, int alpha, int beta) {
        auto child = applyMove(b, m);
        ulong key = updateHash(b, m, child, node.key);
        bool irreversible = m.count || (king(child[m.to]) && !king(b[m.from]));
        ushort clock = irreversible ? 0 : cast(ushort)min(cast(uint)node.clock + 1, ushort.max);
        if (clock >= 80 || (!irreversible && repeatCount(ctx, key, node) >= 2)) return 0;
        ubyte ply = cast(ubyte)(node.ply + 1), base = irreversible ? ply : node.base;
        ctx.path[ply] = key;
        return -negamax(ctx, child, opposite(turn), Node(cast(ubyte)(node.depth - 1), ply, clock, base, key), -beta, -alpha);
    }

    private int negamax(ref Context ctx, const ref Board b, Color turn, Node node, int alpha, int beta) {
        ++ctx.nodes;
        auto legal = legalMoves(b, turn, ctx.variant);
        if (!legal.length) return b[].any!(p => belongs(p, turn)) ? 0 : -mate + node.ply;
        if (!node.depth) return evaluate(b, turn, ctx.variant);
        int alphaInput = alpha;
        auto slot = node.key & (tableSize - 1), cached = ctx.table[slot];
        bool hit = cached.key == node.key;
        if (hit && cached.depth >= node.depth) {
            int score = ttScore(cached.score, node.ply, false);
            final switch (cached.bound) {
                case Bound.exact: return score;
                case Bound.lower: alpha = max(alpha, score); break;
                case Bound.upper: beta = min(beta, score); break;
            }
            if (alpha >= beta) return score;
        }
        order(legal, b, hit ? Nullable!Move(cached.move) : Nullable!Move.init);
        int best = -inf;
        Move chosen;
        foreach (m; legal.items[0 .. legal.length]) {
            int score = childScore(ctx, b, turn, m, node, alpha, beta);
            if (score > best) { best = score; chosen = m; }
            alpha = max(alpha, score);
            if (alpha >= beta) break;
        }
        auto bound = alpha >= beta ? Bound.lower : best > alphaInput ? Bound.exact : Bound.upper;
        if (!ctx.table[slot].key || node.depth >= ctx.table[slot].depth)
            ctx.table[slot] = Entry(node.key, node.depth, ttScore(best, node.ply, true), bound, chosen);
        return best;
    }

}

// Allocation is confined to the table at the search boundary; node search is @nogc.
@safe pure nothrow Nullable!SearchResult search(const ref Board b, Color turn, ubyte depthInput,
        Variant variant, SearchState state = SearchState.init) {
    auto depth = cast(ubyte)clamp(cast(int)depthInput, 1, 24);
    auto legal = legalMoves(b, turn, variant);
    if (!legal.length) return Nullable!SearchResult.init;
    auto ctx = Context(variant, new Entry[tableSize], ulong[26].init, state.history);
    auto node = Node(depth, 0, state.clock, 1, hash(b, turn));
    int best = -inf;
    Move chosen = legal.items[0];
    foreach (m; legal.items[0 .. legal.length]) {
        int score = childScore(ctx, b, turn, m, node, best, inf);
        if (score > best) { best = score; chosen = m; }
    }
    return Nullable!SearchResult(SearchResult(chosen, best, depth, ctx.nodes));
}
