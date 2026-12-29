use damas_rust_poc::{Board, Color, Piece, SearchState, Variant, search, square};

fn forced() -> Board {
    let mut b = Board::default();
    b[square(2, 2)] = Piece::WhitePawn;
    b[square(3, 3)] = Piece::BlackPawn;
    b[square(5, 5)] = Piece::BlackPawn;
    b
}

fn flying() -> Board {
    let mut b = Board::default();
    b[square(4, 4)] = Piece::WhiteKing;
    b[square(6, 6)] = Piece::BlackPawn;
    b[square(0, 0)] = Piece::BlackKing;
    b
}

fn corpus() -> [(&'static str, Board, Variant, u8, u16); 7] {
    let mut promotion = Board::default();
    promotion[square(6, 6)] = Piece::WhitePawn;
    let mut stalemate = Board::default();
    stalemate[square(2, 0)] = Piece::WhitePawn;
    stalemate[square(0, 0)] = Piece::BlackKing;
    stalemate[square(1, 1)] = Piece::BlackPawn;
    stalemate[square(0, 2)] = Piece::BlackPawn;
    stalemate[square(3, 1)] = Piece::BlackPawn;
    let mut clock = Board::default();
    clock[square(4, 4)] = Piece::WhitePawn;
    clock[square(5, 5)] = Piece::WhitePawn;
    clock[square(1, 1)] = Piece::BlackPawn;
    [
        ("opening-english", Board::initial(), Variant::English, 3, 0),
        ("opening-spanish", Board::initial(), Variant::Spanish, 3, 0),
        ("forced-capture", forced(), Variant::English, 3, 0),
        ("flying-king", flying(), Variant::Spanish, 3, 0),
        ("promotion", promotion, Variant::English, 2, 0),
        ("stalemate", stalemate, Variant::English, 3, 0),
        ("draw-clock", clock, Variant::English, 3, 79),
    ]
}

fn benchmark(rounds: usize) -> u64 {
    let mut total = 0;
    for _ in 0..rounds {
        for (board, variant) in [
            (Board::initial(), Variant::English),
            (Board::initial(), Variant::Spanish),
            (flying(), Variant::Spanish),
        ] {
            total += search(board, Color::White, 5, variant, SearchState::default())
                .unwrap()
                .nodes;
        }
    }
    total
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args().skip(1);
    if args.next().as_deref() == Some("--bench") {
        let rounds = match args.next() {
            Some(s) => s.parse()?,
            None => 30,
        };
        if !(1..=10000).contains(&rounds) {
            return Err("invalid rounds".into());
        }
        println!("BENCH:{}", benchmark(rounds));
    } else {
        for (name, board, variant, depth, clock) in corpus() {
            let r = search(
                board,
                Color::White,
                depth,
                variant,
                SearchState {
                    clock,
                    history: None,
                },
            )
            .map_err(|_| "no legal moves")?;
            println!(
                "{name}:{}:{}:{}:{}:{}",
                r.chosen.from, r.chosen.to, r.chosen.count, r.score, r.nodes
            );
        }
    }
    Ok(())
}
