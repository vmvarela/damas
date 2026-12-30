module core_test;

import rules;
import search;
import main : corpus, benchmark, forcedBoard;
import std.traits : EnumMembers;

unittest {
    auto b = initial();
    assert(b[0] == Piece.whitePawn && b[31] == Piece.blackPawn && b[12] == Piece.empty);
    foreach (v; EnumMembers!Variant) {
        assert(legalMoves(b, Color.white, v).length == 7);
        assert(evaluate(b, Color.white, v) == 0);
    }
    foreach (i; 0 .. 32) {
        auto sq = cast(ubyte)i;
        assert(square(row(sq), col(sq)) == sq);
    }
    auto a = ascii(b);
    assert(a[0] == 'w' && a[1] == ' ' && a[25] == '.' && a[57] == 'b');
}

unittest {
    MoveList moves;
    auto m = Move(9, 18);
    m.count = 1;
    m.captured[0] = 13;
    foreach (_; 0 .. 257) moves.put(m);
    auto copy = m;
    copy.captured[11] = 22;
    assert(moves.length == 256 && moves.items[0] == copy);
}

unittest {
    auto b = forcedBoard();
    b[square(2, 6)] = Piece.whitePawn;
    auto legal = legalMoves(b, Color.white, Variant.english);
    assert(legal.length == 1);
    auto m = legal.items[0];
    assert(m.count == 2 && m.to == square(6, 6));
    assert(isLegal(b, Color.white, Variant.english, m) && !isLegal(b, Color.black, Variant.english, m));
    auto child = applyMove(b, m);
    assert(child[square(3, 3)] == Piece.empty && child[square(5, 5)] == Piece.empty && child[m.to] == Piece.whitePawn);
}

unittest {
    Board b;
    b[square(6, 6)] = Piece.whitePawn;
    auto legal = legalMoves(b, Color.white, Variant.english);
    assert(legal.length == 2);
    assert(applyMove(b, legal.items[0])[legal.items[0].to] == Piece.whiteKing);
    b = Board.init;
    b[square(3, 3)] = Piece.whitePawn;
    b[square(2, 2)] = Piece.blackPawn;
    foreach (v; EnumMembers!Variant) {
        auto moves = legalMoves(b, Color.white, v);
        assert(moves.length == 2);
        foreach (m; moves.items[0 .. moves.length]) assert(m.count == 0 && row(m.to) == 4);
    }
}

unittest {
    Board b;
    b[square(4, 4)] = Piece.whiteKing;
    assert(legalMoves(b, Color.white, Variant.spanish).length == 13);
    b = Board.init;
    b[square(1, 1)] = Piece.whiteKing;
    b[square(3, 3)] = Piece.blackPawn;
    auto legal = legalMoves(b, Color.white, Variant.spanish);
    assert(legal.length == 4);
    foreach (m; legal.items[0 .. legal.length]) assert(m.count == 1 && m.captured[0] == square(3, 3));
    b = forcedBoard();
    b[square(4, 0)] = Piece.whitePawn;
    b[square(5, 1)] = Piece.blackPawn;
    auto longest = legalMoves(b, Color.white, Variant.spanish);
    assert(longest.length == 1 && longest.items[0].count == 2);
}

unittest {
    Board b;
    b[square(2, 2)] = b[square(2, 6)] = Piece.whitePawn;
    b[square(3, 3)] = Piece.blackKing;
    b[square(3, 5)] = Piece.blackPawn;
    auto moves = legalMoves(b, Color.white, Variant.spanish);
    assert(moves.length == 1 && moves.items[0].from == square(2, 2));
}

unittest {
    ulong seed = 42;
    foreach (v; EnumMembers!Variant) {
        auto b = initial();
        auto turn = Color.white;
        uint checked;
        foreach (_; 0 .. 160) {
            auto legal = legalMoves(b, turn, v);
            if (!legal.length) {
                b = initial();
                turn = Color.white;
                continue;
            }
            auto m = legal.items[splitmix(seed) % legal.length];
            assert(isLegal(b, turn, v, m));
            auto next = applyMove(b, m);
            assert(updateHash(b, m, next, hash(b, turn)) == hash(next, opposite(turn)));
            b = next;
            turn = opposite(turn);
            ++checked;
        }
        assert(checked >= 100);
    }
}

unittest {
    Board b;
    b[square(2, 2)] = b[square(4, 4)] = Piece.whitePawn;
    b[square(6, 6)] = Piece.blackPawn;
    assert(evaluate(b, Color.white, Variant.english) == 152 && evaluate(b, Color.black, Variant.english) == -152);
    b = Board.init;
    b[square(6, 6)] = Piece.whitePawn;
    assert(evaluate(b, Color.white, Variant.english) == 202);
    b = Board.init;
    b[square(4, 4)] = Piece.whiteKing;
    assert(evaluate(b, Color.white, Variant.spanish) == 544);
}

unittest {
    Board b;
    b[square(4, 2)] = Piece.whiteKing;
    b[square(4, 6)] = Piece.blackKing;
    b[square(6, 6)] = Piece.blackPawn;
    auto child = b;
    child[square(4, 2)] = Piece.empty;
    child[square(3, 1)] = Piece.whiteKing;
    ubyte[ulong] history;
    history[hash(child, Color.black)] = 2;
    auto r = search.search(b, Color.white, 3, Variant.english, SearchState(0, history));
    assert(!r.isNull && r.get.score == 0);
}

unittest {
    Board empty, start = initial();
    assert(search.search(empty, Color.white, 1, Variant.english).isNull);
    auto a = search.search(start, Color.white, 3, Variant.english);
    auto b = search.search(start, Color.white, 3, Variant.english);
    assert(!a.isNull && !b.isNull && a.get == b.get);
}

unittest {
    enum long[5][7] expected = [
        [10, 13, 0, 31, 134], [10, 13, 0, 31, 134], [9, 27, 2, 99999, 1],
        [18, 31, 1, 99997, 13], [27, 30, 0, 99999, 2], [8, 17, 1, 0, 1], [18, 21, 0, 0, 0]
    ];
    foreach (i, p; corpus()) {
        auto result = search.search(p.board, Color.white, p.depth, p.variant, SearchState(p.clock));
        assert(!result.isNull);
        auto r = result.get;
        long[5] actual = [r.chosen.from, r.chosen.to, r.chosen.count, r.score, cast(long)r.nodes];
        assert(actual == expected[i]);
    }
    assert(benchmark(1) == 3573);
}
