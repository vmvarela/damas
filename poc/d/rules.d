module rules;

import std.algorithm : any, max;

enum Color : ubyte { white, black }
enum Variant : ubyte { english, spanish }
enum Piece : ubyte { empty, whitePawn, whiteKing, blackPawn, blackKing }
alias Board = Piece[32];

struct Move {
    ubyte from, to;
    ubyte[12] captured;
    ubyte count;

    bool opEquals(const ref Move other) const @safe pure nothrow @nogc {
        return from == other.from && to == other.to && count == other.count
            && captured[0 .. count] == other.captured[0 .. count];
    }
}

struct MoveList {
    Move[256] items;
    uint length;

    void put(Move move) @safe pure nothrow @nogc {
        if (length < items.length) items[length++] = move;
    }
}

alias Geometry = ubyte[7][4][32];
enum ubyte off = 32;
enum int[2][4] directions = [[-1, -1], [-1, 1], [1, -1], [1, 1]];
immutable Geometry rays = makeGeometry();

@safe pure nothrow @nogc:

ubyte square(int row, int col) { return cast(ubyte)(row * 4 + col / 2); }
int row(ubyte sq) { return sq / 4; }
int col(ubyte sq) { return sq % 4 * 2 + row(sq) % 2; }

Geometry makeGeometry() {
    Geometry g;
    foreach (sq; 0 .. 32) {
        foreach (d, direction; directions) {
            int r = row(cast(ubyte)sq), c = col(cast(ubyte)sq);
            foreach (i; 0 .. 7) {
                r += direction[0];
                c += direction[1];
                g[sq][d][i] = r >= 0 && r < 8 && c >= 0 && c < 8 ? square(r, c) : off;
            }
        }
    }
    return g;
}

Board initial() {
    Board board;
    board[0 .. 12] = Piece.whitePawn;
    board[20 .. 32] = Piece.blackPawn;
    return board;
}

Color opposite(Color turn) { return turn == Color.white ? Color.black : Color.white; }
bool king(Piece p) { return p == Piece.whiteKing || p == Piece.blackKing; }
bool belongs(Piece p, Color turn) {
    return turn == Color.white ? p == Piece.whitePawn || p == Piece.whiteKing
        : p == Piece.blackPawn || p == Piece.blackKing;
}

char[64] ascii(const ref Board b) {
    char[64] outText = ' ';
    foreach (i, p; b) {
        auto sq = cast(ubyte)i;
        outText[row(sq) * 8 + col(sq)] = ".wWbB"[p];
    }
    return outText;
}

int firstDir(Piece p) { return p == Piece.whitePawn ? 2 : 0; }
int endDir(Piece p) { return p == Piece.blackPawn ? 2 : 4; }

Piece promoted(Piece p, ubyte target) {
    if (p == Piece.whitePawn && row(target) == 7) return Piece.whiteKing;
    if (p == Piece.blackPawn && row(target) == 0) return Piece.blackKing;
    return p;
}

Board applyMove(Board b, Move m) {
    auto p = b[m.from];
    b[m.from] = Piece.empty;
    b[m.to] = promoted(p, m.to);
    foreach (sq; m.captured[0 .. m.count]) b[sq] = Piece.empty;
    return b;
}

private void captures(Board b, Color turn, Variant variant, Move m, uint visited, ref MoveList moves) {
    auto p = b[m.from];
    if (m.count && promoted(p, m.to) != p) {
        moves.put(m);
        return;
    }
    bool made = false, flying = variant == Variant.spanish && king(p);
    foreach (d; firstDir(p) .. endDir(p)) {
        const ref ray = rays[m.to][d];
        int n = 0;
        if (flying) {
            while (n < ray.length && ray[n] != off && (ray[n] == m.from || b[ray[n]] == Piece.empty)) ++n;
        }
        if (n >= 6) continue;
        auto enemy = ray[n];
        if (enemy == off || !belongs(b[enemy], opposite(turn))) continue;
        foreach (i; n + 1 .. 7) {
            auto target = ray[i];
            if (target == off || b[target] != Piece.empty) break;
            uint bit = 1u << target;
            if (!(visited & bit)) {
                auto child = b;
                child[enemy] = Piece.empty;
                auto chain = m;
                chain.to = target;
                chain.captured[chain.count++] = enemy;
                captures(child, turn, variant, chain, visited | bit, moves);
                made = true;
            }
            if (!flying) break;
        }
    }
    if (!made && m.count) moves.put(m);
}

private int capturePriority(const ref Board b, Move m) {
    int quality;
    foreach (sq; m.captured[0 .. m.count]) quality += king(b[sq]) ? 1 : 0;
    return m.count * 16 + quality;
}

private void filterCaptures(const ref Board b, ref MoveList moves) {
    int best;
    foreach (m; moves.items[0 .. moves.length]) best = max(best, capturePriority(b, m));
    uint unique;
    foreach (m; moves.items[0 .. moves.length]) {
        if (capturePriority(b, m) != best || moves.items[0 .. unique].any!(old => old == m)) continue;
        moves.items[unique++] = m;
    }
    moves.length = unique;
}

MoveList legalMoves(const ref Board b, Color turn, Variant variant) {
    MoveList moves;
    foreach (i, p; b) {
        auto sq = cast(ubyte)i;
        if (belongs(p, turn)) captures(b, turn, variant, Move(sq, sq), 1u << sq, moves);
    }
    if (variant == Variant.spanish) filterCaptures(b, moves);
    if (moves.length) return moves;
    foreach (i, p; b) {
        if (!belongs(p, turn)) continue;
        bool flying = variant == Variant.spanish && king(p);
        foreach (d; firstDir(p) .. endDir(p)) {
            foreach (to; rays[i][d]) {
                if (to == off || b[to] != Piece.empty) break;
                moves.put(Move(cast(ubyte)i, to));
                if (!flying) break;
            }
        }
    }
    return moves;
}

bool isLegal(const ref Board b, Color turn, Variant variant, Move m) {
    auto moves = legalMoves(b, turn, variant);
    return moves.items[0 .. moves.length].any!(candidate => candidate == m);
}

private int destinations(const ref Board b, ubyte sq, Variant variant) {
    auto p = b[sq];
    bool flying = variant == Variant.spanish && king(p);
    int count;
    foreach (d; firstDir(p) .. endDir(p)) {
        foreach (to; rays[sq][d]) {
            if (to == off || b[to] != Piece.empty) break;
            ++count;
            if (!flying) break;
        }
    }
    return count;
}

int evaluate(const ref Board b, Color turn, Variant variant) {
    int score;
    foreach (i, p; b) {
        if (p == Piece.empty) continue;
        auto sq = cast(ubyte)i;
        bool white = belongs(p, Color.white);
        int c = col(sq), mobility = destinations(b, sq, variant), value;
        if (king(p)) {
            value = (variant == Variant.english ? 300 : 500) + 3 * mobility;
            if (c == 3 || c == 4) value += 5;
        } else {
            int advance = white ? row(sq) : 7 - row(sq);
            value = 100 + 10 * advance + mobility;
            if (advance == 6 && mobility > 0) value += 40;
            if (c == 0 || c == 7) {
                value -= 10;
                bool canCapture;
                foreach (d; firstDir(p) .. endDir(p)) {
                    auto mid = rays[sq][d][0], to = rays[sq][d][1];
                    if (mid != off && to != off && belongs(b[mid], white ? Color.black : Color.white)
                        && b[to] == Piece.empty) canCapture = true;
                }
                if (!mobility && !canCapture) value -= 50;
            }
        }
        score += belongs(p, turn) ? value : -value;
    }
    return score;
}
