#![forbid(unsafe_code)]

use std::{
    cmp::Reverse,
    collections::HashMap,
    ops::{Index, IndexMut},
};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Color {
    White,
    Black,
}

impl Color {
    pub fn opposite(self) -> Self {
        match self {
            Self::White => Self::Black,
            Self::Black => Self::White,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Variant {
    English,
    Spanish,
}

#[repr(u8)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Piece {
    #[default]
    Empty,
    WhitePawn,
    WhiteKing,
    BlackPawn,
    BlackKing,
}

impl Piece {
    pub fn color(self) -> Option<Color> {
        match self {
            Self::WhitePawn | Self::WhiteKing => Some(Color::White),
            Self::BlackPawn | Self::BlackKing => Some(Color::Black),
            Self::Empty => None,
        }
    }

    pub fn is_king(self) -> bool {
        matches!(self, Self::WhiteKing | Self::BlackKing)
    }

    fn dirs(self) -> std::ops::Range<usize> {
        match self {
            Self::WhitePawn => 2..4,
            Self::BlackPawn => 0..2,
            Self::WhiteKing | Self::BlackKing => 0..4,
            Self::Empty => 0..0,
        }
    }

    fn promote(self, to: u8) -> Self {
        match (self, to / 4) {
            (Self::WhitePawn, 7) => Self::WhiteKing,
            (Self::BlackPawn, 0) => Self::BlackKing,
            _ => self,
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Board(pub [Piece; 32]);

impl Index<u8> for Board {
    type Output = Piece;
    fn index(&self, sq: u8) -> &Piece {
        &self.0[usize::from(sq)]
    }
}

impl IndexMut<u8> for Board {
    fn index_mut(&mut self, sq: u8) -> &mut Piece {
        &mut self.0[usize::from(sq)]
    }
}

pub const fn square(row: u8, col: u8) -> u8 {
    row * 4 + col / 2
}

pub const fn coords(sq: u8) -> (u8, u8) {
    (sq / 4, (sq % 4) * 2 + (sq / 4) % 2)
}

impl Board {
    pub fn initial() -> Self {
        let mut b = Self::default();
        b.0[..12].fill(Piece::WhitePawn);
        b.0[20..].fill(Piece::BlackPawn);
        b
    }

    pub fn ascii(self) -> [u8; 64] {
        let mut out = [b' '; 64];
        for sq in 0..32 {
            let (r, c) = coords(sq);
            out[usize::from(r * 8 + c)] = b".wWbB"[self[sq] as usize];
        }
        out
    }

    pub fn applied(mut self, m: Move) -> Self {
        let piece = self[m.from].promote(m.to);
        self[m.from] = Piece::Empty;
        self[m.to] = piece;
        for &sq in m.captures() {
            self[sq] = Piece::Empty;
        }
        self
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Move {
    pub from: u8,
    pub to: u8,
    pub captured: [u8; 12],
    pub count: u8,
}

impl Move {
    pub fn captures(&self) -> &[u8] {
        &self.captured[..usize::from(self.count)]
    }

    pub fn same(self, other: Self) -> bool {
        self.from == other.from && self.to == other.to && self.captures() == other.captures()
    }
}

pub struct MoveList {
    entries: [Move; 256],
    len: usize,
}

impl Default for MoveList {
    fn default() -> Self {
        Self {
            entries: [Move::default(); 256],
            len: 0,
        }
    }
}

impl MoveList {
    pub fn as_slice(&self) -> &[Move] {
        &self.entries[..self.len]
    }
    pub fn len(&self) -> usize {
        self.len
    }
    pub fn is_empty(&self) -> bool {
        self.len == 0
    }

    pub fn push(&mut self, m: Move) {
        if self.len < self.entries.len() {
            self.entries[self.len] = m;
            self.len += 1;
        }
    }
}

const OFF: u8 = 32;
const DIRS: [(i8, i8); 4] = [(-1, -1), (-1, 1), (1, -1), (1, 1)];

const fn make_rays() -> [[[u8; 7]; 4]; 32] {
    let mut rays = [[[OFF; 7]; 4]; 32];
    let mut sq = 0;
    while sq < 32 {
        let (r, c) = coords(sq as u8);
        let mut d = 0;
        while d < 4 {
            let (dr, dc) = DIRS[d];
            let mut n = 0;
            let (mut row, mut col) = (r as i8, c as i8);
            while n < 7 {
                row += dr;
                col += dc;
                if row < 0 || row >= 8 || col < 0 || col >= 8 {
                    break;
                }
                rays[sq][d][n] = square(row as u8, col as u8);
                n += 1;
            }
            d += 1;
        }
        sq += 1;
    }
    rays
}

const RAYS: [[[u8; 7]; 4]; 32] = make_rays();

fn captures(
    board: Board,
    turn: Color,
    variant: Variant,
    m: Move,
    visited: u32,
    out: &mut MoveList,
) {
    let piece = board[m.from];
    if m.count > 0 && piece.promote(m.to) != piece {
        out.push(m);
        return;
    }
    let flying = variant == Variant::Spanish && piece.is_king();
    let mut made = false;
    for d in piece.dirs() {
        let ray = &RAYS[usize::from(m.to)][d];
        let enemy_i = if flying {
            ray.iter()
                .position(|&sq| sq == OFF || (sq != m.from && board[sq] != Piece::Empty))
                .unwrap_or(7)
        } else {
            0
        };
        if enemy_i >= 6 {
            continue;
        }
        let enemy = ray[enemy_i];
        if enemy == OFF || board[enemy].color() != Some(turn.opposite()) {
            continue;
        }
        for &to in &ray[enemy_i + 1..] {
            if to == OFF || board[to] != Piece::Empty {
                break;
            }
            let bit = 1u32 << to;
            if visited & bit == 0 {
                let mut child = board;
                child[enemy] = Piece::Empty;
                let mut chain = Move {
                    to,
                    count: m.count + 1,
                    ..m
                };
                chain.captured[usize::from(m.count)] = enemy;
                captures(child, turn, variant, chain, visited | bit, out);
                made = true;
            }
            if !flying {
                break;
            }
        }
    }
    if !made && m.count > 0 {
        out.push(m);
    }
}

fn capture_priority(board: Board, m: Move) -> (u8, usize) {
    (
        m.count,
        m.captures()
            .iter()
            .filter(|&&sq| board[sq].is_king())
            .count(),
    )
}

fn capture_laws(board: Board, moves: &mut MoveList) {
    let best = moves
        .as_slice()
        .iter()
        .map(|&m| capture_priority(board, m))
        .max();
    let mut unique = 0;
    for i in 0..moves.len {
        let m = moves.entries[i];
        if Some(capture_priority(board, m)) == best
            && !moves.entries[..unique].iter().any(|&old| old.same(m))
        {
            moves.entries[unique] = m;
            unique += 1;
        }
    }
    moves.len = unique;
}

pub fn legal_moves(board: Board, turn: Color, variant: Variant) -> MoveList {
    let mut moves = MoveList::default();
    for sq in 0..32 {
        if board[sq].color() == Some(turn) {
            captures(
                board,
                turn,
                variant,
                Move {
                    from: sq,
                    to: sq,
                    ..Move::default()
                },
                1 << sq,
                &mut moves,
            );
        }
    }
    if variant == Variant::Spanish {
        capture_laws(board, &mut moves);
    }
    if !moves.is_empty() {
        return moves;
    }
    for sq in 0..32 {
        let piece = board[sq];
        if piece.color() != Some(turn) {
            continue;
        }
        let flying = variant == Variant::Spanish && piece.is_king();
        for d in piece.dirs() {
            for &to in &RAYS[usize::from(sq)][d] {
                if to == OFF || board[to] != Piece::Empty {
                    break;
                }
                moves.push(Move {
                    from: sq,
                    to,
                    ..Move::default()
                });
                if !flying {
                    break;
                }
            }
        }
    }
    moves
}

pub fn is_legal(board: Board, turn: Color, variant: Variant, m: Move) -> bool {
    legal_moves(board, turn, variant)
        .as_slice()
        .iter()
        .any(|&candidate| candidate.same(m))
}

fn destinations(board: Board, sq: u8, variant: Variant) -> i32 {
    let piece = board[sq];
    let flying = variant == Variant::Spanish && piece.is_king();
    piece
        .dirs()
        .map(|d| {
            let ray = &RAYS[usize::from(sq)][d][..if flying { 7 } else { 1 }];
            ray.iter()
                .take_while(|&&to| to != OFF && board[to] == Piece::Empty)
                .count() as i32
        })
        .sum()
}

pub fn evaluate(board: Board, turn: Color, variant: Variant) -> i32 {
    let mut score = 0;
    for sq in 0..32 {
        let piece = board[sq];
        let Some(color) = piece.color() else {
            continue;
        };
        let (row, col) = coords(sq);
        let mobility = destinations(board, sq, variant);
        let value = if piece.is_king() {
            let material = if variant == Variant::English {
                300
            } else {
                500
            };
            material + if (3..=4).contains(&col) { 5 } else { 0 } + 3 * mobility
        } else {
            let advancement = if color == Color::White { row } else { 7 - row };
            let promotion = if advancement == 6 && mobility > 0 {
                40
            } else {
                0
            };
            let edge_penalty = if col == 0 || col == 7 {
                let can_capture = piece.dirs().any(|d| {
                    let [mid, to, ..] = RAYS[usize::from(sq)][d];
                    mid != OFF
                        && to != OFF
                        && board[mid].color() == Some(color.opposite())
                        && board[to] == Piece::Empty
                });
                if mobility == 0 && !can_capture {
                    60
                } else {
                    10
                }
            } else {
                0
            };
            100 + 10 * i32::from(advancement) + mobility + promotion - edge_penalty
        };
        score += if color == turn { value } else { -value };
    }
    score
}

struct Keys {
    pieces: [[u64; 5]; 32],
    turn: u64,
}

const fn splitmix(seed: &mut u64) -> u64 {
    *seed = seed.wrapping_add(0x9E3779B97F4A7C15);
    let mut x = *seed;
    x = (x ^ (x >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
    x = (x ^ (x >> 27)).wrapping_mul(0x94D049BB133111EB);
    x ^ (x >> 31)
}

const fn make_keys() -> Keys {
    let mut seed = 0x9E3779B97F4A7C15;
    let mut pieces = [[0; 5]; 32];
    let mut sq = 0;
    while sq < 32 {
        let mut p = 0;
        while p < 5 {
            pieces[sq][p] = splitmix(&mut seed);
            p += 1;
        }
        sq += 1;
    }
    Keys {
        pieces,
        turn: splitmix(&mut seed),
    }
}

const KEYS: Keys = make_keys();

fn piece_key(sq: u8, piece: Piece) -> u64 {
    KEYS.pieces[usize::from(sq)][piece as usize]
}

pub fn hash(board: Board, turn: Color) -> u64 {
    let mut h = if turn == Color::White { 0 } else { KEYS.turn };
    for sq in 0..32 {
        if board[sq] != Piece::Empty {
            h ^= piece_key(sq, board[sq]);
        }
    }
    if h == 0 { 1 } else { h }
}

pub fn update_hash(board: Board, m: Move, parent: u64) -> u64 {
    let mut h = parent
        ^ KEYS.turn
        ^ piece_key(m.from, board[m.from])
        ^ piece_key(m.to, board[m.from].promote(m.to));
    for &sq in m.captures() {
        h ^= piece_key(sq, board[sq]);
    }
    if h == 0 { 1 } else { h }
}

const MATE: i32 = 100_000;
const INF: i32 = i32::MAX;
const MAX_DEPTH: u8 = 24;
const TT_SIZE: usize = 1 << 16;

#[derive(Clone, Copy, Default)]
enum Bound {
    #[default]
    Exact,
    Lower,
    Upper,
}

#[derive(Clone, Copy, Default)]
struct Entry {
    key: u64,
    depth: u8,
    score: i32,
    bound: Bound,
    m: Move,
}

#[derive(Default)]
pub struct SearchState<'a> {
    pub clock: u16,
    pub history: Option<&'a HashMap<u64, u8>>,
}

struct Context<'a> {
    table: Vec<Entry>,
    path: [u64; MAX_DEPTH as usize + 2],
    history: Option<&'a HashMap<u64, u8>>,
    variant: Variant,
    nodes: u64,
}

#[derive(Debug)]
pub struct SearchResult {
    pub chosen: Move,
    pub score: i32,
    pub depth: u8,
    pub nodes: u64,
}

#[derive(Debug)]
pub struct NoMoves;

#[derive(Clone, Copy)]
struct Node {
    depth: u8,
    ply: u8,
    clock: u16,
    base: u8,
    key: u64,
}

fn priority(m: Move, board: Board, hint: Option<Move>) -> i32 {
    if hint.is_some_and(|h| (h.from, h.to, h.count) == (m.from, m.to, m.count)) {
        return 1_000_000;
    }
    let piece_value = |p: Piece| if p.is_king() { 300 } else { 100 };
    if m.count == 0 {
        0
    } else {
        10 * piece_value(board[m.captured[0]]) - piece_value(board[m.from])
    }
}

fn tt_score(score: i32, ply: u8, storing: bool) -> i32 {
    let offset = i32::from(ply) * if storing { 1 } else { -1 };
    if score >= MATE - 1024 {
        score + offset
    } else if score <= -MATE + 1024 {
        score - offset
    } else {
        score
    }
}

impl Context<'_> {
    fn repeat_count(&self, key: u64, node: Node) -> usize {
        let historical = self.history.and_then(|h| h.get(&key)).copied().unwrap_or(0);
        usize::from(historical)
            + (usize::from(node.base)..=usize::from(node.ply))
                .filter(|&i| self.path[i] == key)
                .count()
    }

    fn child_score(
        &mut self,
        board: Board,
        turn: Color,
        m: Move,
        node: Node,
        alpha: i32,
        beta: i32,
    ) -> i32 {
        let child = board.applied(m);
        let key = update_hash(board, m, node.key);
        let irreversible = m.count > 0 || (child[m.to].is_king() && !board[m.from].is_king());
        let clock = if irreversible {
            0
        } else {
            node.clock.saturating_add(1)
        };
        if clock >= 80 || (!irreversible && self.repeat_count(key, node) >= 2) {
            return 0;
        }
        let ply = node.ply + 1;
        self.path[usize::from(ply)] = key;
        let base = if irreversible { ply } else { node.base };
        -self.negamax(
            child,
            turn.opposite(),
            Node {
                depth: node.depth - 1,
                ply,
                clock,
                base,
                key,
            },
            -beta,
            -alpha,
        )
    }

    fn negamax(
        &mut self,
        board: Board,
        turn: Color,
        node: Node,
        mut alpha: i32,
        mut beta: i32,
    ) -> i32 {
        self.nodes += 1;
        let mut legal = legal_moves(board, turn, self.variant);
        if legal.is_empty() {
            return if board.0.iter().any(|p| p.color() == Some(turn)) {
                0
            } else {
                -MATE + i32::from(node.ply)
            };
        }
        if node.depth == 0 {
            return evaluate(board, turn, self.variant);
        }
        let alpha_input = alpha;
        let slot = (node.key as usize) & (TT_SIZE - 1);
        let cached = self.table[slot];
        let hit = cached.key == node.key;
        if hit && cached.depth >= node.depth {
            let score = tt_score(cached.score, node.ply, false);
            match cached.bound {
                Bound::Exact => return score,
                Bound::Lower => alpha = alpha.max(score),
                Bound::Upper => beta = beta.min(score),
            }
            if alpha >= beta {
                return score;
            }
        }
        let hint = hit.then_some(cached.m);
        legal.entries[..legal.len].sort_by_key(|&m| Reverse(priority(m, board, hint)));
        let mut best = -INF;
        let mut chosen = Move::default();
        for &m in legal.as_slice() {
            let score = self.child_score(board, turn, m, node, alpha, beta);
            if score > best {
                best = score;
                chosen = m;
            }
            alpha = alpha.max(score);
            if alpha >= beta {
                break;
            }
        }
        let bound = if alpha >= beta {
            Bound::Lower
        } else if best > alpha_input {
            Bound::Exact
        } else {
            Bound::Upper
        };
        if self.table[slot].key == 0 || self.table[slot].depth <= node.depth {
            self.table[slot] = Entry {
                key: node.key,
                depth: node.depth,
                score: tt_score(best, node.ply, true),
                bound,
                m: chosen,
            };
        }
        best
    }
}

pub fn search(
    board: Board,
    turn: Color,
    depth: u8,
    variant: Variant,
    state: SearchState<'_>,
) -> Result<SearchResult, NoMoves> {
    let depth = depth.clamp(1, MAX_DEPTH);
    let legal = legal_moves(board, turn, variant);
    let Some(&first) = legal.as_slice().first() else {
        return Err(NoMoves);
    };
    let mut ctx = Context {
        table: vec![Entry::default(); TT_SIZE],
        path: [0; MAX_DEPTH as usize + 2],
        history: state.history,
        variant,
        nodes: 0,
    };
    let node = Node {
        depth,
        ply: 0,
        clock: state.clock,
        base: 1,
        key: hash(board, turn),
    };
    let (mut chosen, mut best) = (first, -INF);
    for &m in legal.as_slice() {
        let score = ctx.child_score(board, turn, m, node, best, INF);
        if score > best {
            best = score;
            chosen = m;
        }
    }
    Ok(SearchResult {
        chosen,
        score: best,
        depth,
        nodes: ctx.nodes,
    })
}
