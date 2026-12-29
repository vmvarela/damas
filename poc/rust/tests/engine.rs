use damas_rust_poc::*;
use std::collections::HashMap;

fn position(pieces: &[(u8, u8, Piece)]) -> Board {
    let mut b = Board::default();
    for &(r, c, p) in pieces {
        b[square(r, c)] = p;
    }
    b
}

#[test]
fn starting_board() {
    let b = Board::initial();
    assert_eq!(
        (b[0], b[31], b[12]),
        (Piece::WhitePawn, Piece::BlackPawn, Piece::Empty)
    );
    for v in [Variant::English, Variant::Spanish] {
        assert_eq!(legal_moves(b, Color::White, v).len(), 7);
        assert_eq!(evaluate(b, Color::White, v), 0);
    }
    for sq in 0..32 {
        let (r, c) = coords(sq);
        assert_eq!(square(r, c), sq);
    }
    let ascii = b.ascii();
    assert_eq!(
        (ascii[0], ascii[1], ascii[25], ascii[57]),
        (b'w', b' ', b'.', b'b')
    );
}

#[test]
fn capacity_and_move_equality() {
    let mut list = MoveList::default();
    let mut m = Move {
        from: 9,
        to: 18,
        count: 1,
        ..Move::default()
    };
    m.captured[0] = 13;
    for _ in 0..257 {
        list.push(m);
    }
    assert_eq!(list.len(), 256);
    let mut same = m;
    same.captured[11] = 22;
    assert!(list.as_slice()[0].same(same));
}

#[test]
fn capture_chain_and_legality() {
    let b = position(&[
        (2, 2, Piece::WhitePawn),
        (3, 3, Piece::BlackPawn),
        (5, 5, Piece::BlackPawn),
        (2, 6, Piece::WhitePawn),
    ]);
    let moves = legal_moves(b, Color::White, Variant::English);
    assert_eq!(moves.len(), 1);
    let m = moves.as_slice()[0];
    assert_eq!((m.count, m.to), (2, square(6, 6)));
    assert!(is_legal(b, Color::White, Variant::English, m));
    assert!(!is_legal(b, Color::Black, Variant::English, m));
    let child = b.applied(m);
    assert_eq!(
        (child[square(3, 3)], child[square(5, 5)], child[m.to]),
        (Piece::Empty, Piece::Empty, Piece::WhitePawn)
    );
}

#[test]
fn promotion_and_forward_pawns() {
    let b = position(&[(6, 6, Piece::WhitePawn)]);
    let legal = legal_moves(b, Color::White, Variant::English);
    assert_eq!(legal.len(), 2);
    let m = legal.as_slice()[0];
    assert_eq!(b.applied(m)[m.to], Piece::WhiteKing);
    let b = position(&[(3, 3, Piece::WhitePawn), (2, 2, Piece::BlackPawn)]);
    for v in [Variant::English, Variant::Spanish] {
        let legal = legal_moves(b, Color::White, v);
        assert_eq!(legal.len(), 2);
        assert!(
            legal
                .as_slice()
                .iter()
                .all(|m| m.count == 0 && coords(m.to).0 == 4)
        );
    }
}

#[test]
fn flying_kings_and_quantity_law() {
    let b = position(&[(4, 4, Piece::WhiteKing)]);
    assert_eq!(legal_moves(b, Color::White, Variant::Spanish).len(), 13);
    let b = position(&[(1, 1, Piece::WhiteKing), (3, 3, Piece::BlackPawn)]);
    let moves = legal_moves(b, Color::White, Variant::Spanish);
    assert_eq!(moves.len(), 4);
    assert!(
        moves
            .as_slice()
            .iter()
            .all(|m| m.captures() == [square(3, 3)])
    );
    let b = position(&[
        (2, 2, Piece::WhitePawn),
        (3, 3, Piece::BlackPawn),
        (5, 5, Piece::BlackPawn),
        (4, 0, Piece::WhitePawn),
        (5, 1, Piece::BlackPawn),
    ]);
    let moves = legal_moves(b, Color::White, Variant::Spanish);
    assert_eq!(moves.len(), 1);
    assert_eq!(moves.as_slice()[0].count, 2);
}

#[test]
fn quality_law() {
    let b = position(&[
        (2, 2, Piece::WhitePawn),
        (3, 3, Piece::BlackKing),
        (2, 6, Piece::WhitePawn),
        (3, 5, Piece::BlackPawn),
    ]);
    let moves = legal_moves(b, Color::White, Variant::Spanish);
    assert_eq!(moves.len(), 1);
    assert_eq!(moves.as_slice()[0].from, square(2, 2));
}

#[test]
fn generated_positions_hash_and_legality() {
    let mut seed = 42u64;
    for v in [Variant::English, Variant::Spanish] {
        let mut b = Board::initial();
        let mut turn = Color::White;
        let mut checked = 0;
        for _ in 0..160 {
            let legal = legal_moves(b, turn, v);
            if legal.is_empty() {
                b = Board::initial();
                turn = Color::White;
                continue;
            }
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            let m = legal.as_slice()[(seed % legal.len() as u64) as usize];
            assert!(is_legal(b, turn, v, m));
            let next = b.applied(m);
            assert_eq!(
                update_hash(b, m, hash(b, turn)),
                hash(next, turn.opposite())
            );
            b = next;
            turn = turn.opposite();
            checked += 1;
        }
        assert!(checked >= 100);
    }
}

#[test]
fn evaluation_regressions() {
    let b = position(&[
        (2, 2, Piece::WhitePawn),
        (4, 4, Piece::WhitePawn),
        (6, 6, Piece::BlackPawn),
    ]);
    assert_eq!(evaluate(b, Color::White, Variant::English), 152);
    assert_eq!(evaluate(b, Color::Black, Variant::English), -152);
    let b = position(&[(6, 6, Piece::WhitePawn)]);
    assert_eq!(evaluate(b, Color::White, Variant::English), 202);
    let b = position(&[(4, 4, Piece::WhiteKing)]);
    assert_eq!(evaluate(b, Color::White, Variant::Spanish), 544);
}

#[test]
fn repetition() {
    let b = position(&[
        (4, 2, Piece::WhiteKing),
        (4, 6, Piece::BlackKing),
        (6, 6, Piece::BlackPawn),
    ]);
    let child = position(&[
        (3, 1, Piece::WhiteKing),
        (4, 6, Piece::BlackKing),
        (6, 6, Piece::BlackPawn),
    ]);
    let history = HashMap::from([(hash(child, Color::Black), 2)]);
    let r = search(
        b,
        Color::White,
        3,
        Variant::English,
        SearchState {
            clock: 0,
            history: Some(&history),
        },
    )
    .unwrap();
    assert_eq!(r.score, 0);
}

#[test]
fn deterministic_search_and_no_moves() {
    let b = Board::initial();
    let a = search(b, Color::White, 3, Variant::English, SearchState::default()).unwrap();
    let c = search(b, Color::White, 3, Variant::English, SearchState::default()).unwrap();
    assert!(a.chosen.same(c.chosen) && a.score == c.score && a.nodes == c.nodes);
    assert!(
        search(
            Board::default(),
            Color::White,
            1,
            Variant::English,
            SearchState::default()
        )
        .is_err()
    );
}
