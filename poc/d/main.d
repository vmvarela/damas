module main;

import rules;
import search;
import std.stdio : writefln;
import std.conv : to;

struct Position { string name; Board board; Variant variant; ubyte depth; ushort clock; }

Board forcedBoard() @safe pure nothrow @nogc {
    Board b;
    b[square(2, 2)] = Piece.whitePawn;
    b[square(3, 3)] = b[square(5, 5)] = Piece.blackPawn;
    return b;
}

Board flyingBoard() @safe pure nothrow @nogc {
    Board b;
    b[square(4, 4)] = Piece.whiteKing;
    b[square(6, 6)] = Piece.blackPawn;
    b[square(0, 0)] = Piece.blackKing;
    return b;
}

Position[7] corpus() @safe pure nothrow @nogc {
    Board promotion, stalemate, clock;
    promotion[square(6, 6)] = Piece.whitePawn;
    stalemate[square(2, 0)] = Piece.whitePawn;
    stalemate[square(0, 0)] = Piece.blackKing;
    stalemate[square(1, 1)] = stalemate[square(0, 2)] = stalemate[square(3, 1)] = Piece.blackPawn;
    clock[square(4, 4)] = clock[square(5, 5)] = Piece.whitePawn;
    clock[square(1, 1)] = Piece.blackPawn;
    return [
        Position("opening-english", initial(), Variant.english, 3),
        Position("opening-spanish", initial(), Variant.spanish, 3),
        Position("forced-capture", forcedBoard(), Variant.english, 3),
        Position("flying-king", flyingBoard(), Variant.spanish, 3),
        Position("promotion", promotion, Variant.english, 2),
        Position("stalemate", stalemate, Variant.english, 3),
        Position("draw-clock", clock, Variant.english, 3, 79)
    ];
}

ulong benchmark(int rounds) {
    ulong total;
    auto b = initial(), f = flyingBoard();
    foreach (_; 0 .. rounds) {
        total += search.search(b, Color.white, 5, Variant.english).get.nodes;
        total += search.search(b, Color.white, 5, Variant.spanish).get.nodes;
        total += search.search(f, Color.white, 5, Variant.spanish).get.nodes;
    }
    return total;
}

int main(string[] args) {
    if (args.length > 1 && args[1] == "--bench") {
        int rounds = 30;
        if (args.length > 2) {
            try { rounds = args[2].to!int; }
            catch (Exception) { return 1; }
            if (rounds < 1 || rounds > 10000) return 1;
        }
        writefln("BENCH:%d", benchmark(rounds));
        return 0;
    }
    foreach (p; corpus()) {
        auto result = search.search(p.board, Color.white, p.depth, p.variant, SearchState(p.clock));
        if (result.isNull) return 1;
        auto r = result.get;
        writefln("%s:%d:%d:%d:%d:%d", p.name, r.chosen.from, r.chosen.to, r.chosen.count, r.score, r.nodes);
    }
    return 0;
}
