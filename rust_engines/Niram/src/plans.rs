//! The plans of Niram. A plan is a familiar idea, such as attacking the king
//! or pushing a passed pawn. Each plan gives two numbers: a weight that says how well
//! the plan suits a position, and a score that says how well a move serves the plan.
//! The engine holds one plan for several moves and prefers the candidate move with
//! the highest score, so its moves in a row serve one idea.

use crate::attacks::{KNIGHT_ATTACKS, PAWN_ATTACKS, in_check};
use crate::board::{
    BISHOP, EMPTY, KING, KNIGHT, Move, PAWN, Position, QUEEN, ROOK, move_promotion, move_start,
    move_target,
};
use crate::evaluation::PIECE_VALUES;
use crate::make_move::make_move;
use crate::search::{captured_kind, material};

pub const PLAN_COUNT: usize = 10;

const KING_ATTACK: usize = 0;
const PAWN_STORM: usize = 1;
const PASSED_PAWN: usize = 2;
const OPEN_FILE: usize = 3;
const SIMPLIFY: usize = 4;
const KNIGHT_OUTPOST: usize = 5;
const CENTER: usize = 6;
const DEVELOPMENT: usize = 7;
const QUEENSIDE_PUSH: usize = 8;
const KING_ACTIVITY: usize = 9;

/// The name of each plan, one word each so a UCI option can carry it.
pub const PLAN_NAMES: [&str; PLAN_COUNT] = [
    "KingAttack",
    "PawnStorm",
    "PassedPawn",
    "OpenFile",
    "Simplify",
    "KnightOutpost",
    "Center",
    "Development",
    "QueensidePush",
    "KingActivity",
];

const FILE_A: u64 = 0x0101_0101_0101_0101; // The squares a8 to a1

/// Row 0 is rank 8, and column 0 is file a.
fn row(square: usize) -> i32 {
    (square / 8) as i32
}

fn col(square: usize) -> i32 {
    (square % 8) as i32
}

/// The number of king steps between two squares.
fn distance(first: usize, second: usize) -> i32 {
    (row(first) - row(second))
        .abs()
        .max((col(first) - col(second)).abs())
}

/// The rank of a square counted from the side's own back rank, 1 to 8.
fn rank_for(square: usize, white: bool) -> i32 {
    if white {
        8 - row(square)
    } else {
        row(square) + 1
    }
}

/// The king steps from a square to the nearest of the four center squares, 0 to 3.
fn center_distance(square: usize) -> i32 {
    let rows = if row(square) <= 3 {
        3 - row(square)
    } else {
        row(square) - 4
    };
    let cols = if col(square) <= 3 {
        3 - col(square)
    } else {
        col(square) - 4
    };
    rows.max(cols)
}

fn pieces(position: &Position, white: bool, kind: u8) -> u64 {
    position.by_side[usize::from(!white)] & position.by_kind[kind as usize]
}

fn king_square(position: &Position, white: bool) -> usize {
    pieces(position, white, KING).trailing_zeros() as usize
}

fn file_of(column: i32) -> u64 {
    FILE_A << column
}

/// The file of a column and the files beside it.
fn near_files(column: i32) -> u64 {
    let mut files = file_of(column);
    if column > 0 {
        files |= file_of(column - 1);
    }
    if column < 7 {
        files |= file_of(column + 1);
    }
    files
}

/// The squares on the rows a pawn of the side on the square has yet to cross.
fn ahead(square: usize, white: bool) -> u64 {
    if white {
        (1u64 << (row(square) * 8)) - 1 // Row 0 is rank 8, so White's pawns go to row 0
    } else if row(square) == 7 {
        0
    } else {
        !((1u64 << ((row(square) + 1) * 8)) - 1)
    }
}

/// Return true if no enemy pawn stands ahead of the square on its file or the files
/// beside it, so a pawn of the side on the square is a passed pawn.
fn is_passed(position: &Position, square: usize, white: bool) -> bool {
    pieces(position, !white, PAWN) & near_files(col(square)) & ahead(square, white) == 0
}

/// The outpost squares of the side: on its ranks 4 to 6, guarded by one of its pawns,
/// free of its own pieces, and out of reach of every enemy pawn.
fn outposts(position: &Position, white: bool) -> u64 {
    let own = position.by_side[usize::from(!white)];
    let own_pawns = pieces(position, white, PAWN);
    let enemy_pawns = pieces(position, !white, PAWN);
    let mut squares = 0;
    for square in 0..64 {
        if !(4..=6).contains(&rank_for(square, white)) || own & (1u64 << square) != 0 {
            continue;
        }
        // An enemy pawn standing on the square would attack the squares from which
        // an own pawn guards it
        let guarded = PAWN_ATTACKS[usize::from(white)][square] & own_pawns != 0;
        let beside = near_files(col(square)) & !file_of(col(square));
        if guarded && enemy_pawns & beside & ahead(square, white) == 0 {
            squares |= 1u64 << square;
        }
    }
    squares
}

/// The knights, bishops, rooks, and queens of both sides.
fn piece_count(position: &Position) -> u32 {
    let kinds = &position.by_kind;
    (kinds[KNIGHT as usize] | kinds[BISHOP as usize] | kinds[ROOK as usize] | kinds[QUEEN as usize])
        .count_ones()
}

/// The knights and bishops of the side still on its back rank, plus one while the
/// side keeps a castling right.
fn undeveloped(position: &Position, white: bool) -> u32 {
    let back_rank: u64 = if white { 0xFF << 56 } else { 0xFF };
    let minors = pieces(position, white, KNIGHT) | pieces(position, white, BISHOP);
    let rights = if white {
        position.castling & 3
    } else {
        position.castling & 12
    };
    (minors & back_rank).count_ones() + u32::from(rights != 0)
}

/// The king steps from a square to the nearest pawn of either side.
fn nearest_pawn(position: &Position, square: usize) -> i32 {
    let mut pawns = position.by_kind[PAWN as usize];
    let mut nearest = 8;
    while pawns != 0 {
        nearest = nearest.min(distance(square, pawns.trailing_zeros() as usize));
        pawns &= pawns - 1;
    }
    nearest
}

/// Return how well the plan suits the side to move: 0 when the plan does not apply,
/// and a larger number for a plan a player would reach for sooner.
pub fn plan_weight(plan: usize, position: &Position) -> i32 {
    let white = position.white;
    let own_king = col(king_square(position, white));
    let enemy_king = col(king_square(position, !white));
    let own_pawns = pieces(position, white, PAWN);
    let own_rooks = pieces(position, white, ROOK);
    let own_queens = pieces(position, white, QUEEN);
    let developed = undeveloped(position, white) <= 1;
    match plan {
        KING_ATTACK => {
            if own_queens != 0 && developed {
                return 2;
            }
            0
        }
        PAWN_STORM => {
            // The kings stand on opposite wings, so advancing pawns bare no own king
            let opposite = (own_king <= 2 && enemy_king >= 5) || (own_king >= 5 && enemy_king <= 2);
            if opposite && (own_queens | own_rooks) != 0 {
                return 5;
            }
            0
        }
        PASSED_PAWN => {
            let mut pawns = own_pawns;
            while pawns != 0 {
                if is_passed(position, pawns.trailing_zeros() as usize, white) {
                    return 4;
                }
                pawns &= pawns - 1;
            }
            0
        }
        OPEN_FILE => {
            // A file with no own pawn and no own rook is a file to take
            for column in 0..8 {
                let file = file_of(column);
                if own_rooks != 0 && own_pawns & file == 0 && own_rooks & file == 0 {
                    return 3;
                }
            }
            0
        }
        SIMPLIFY => {
            // The side ahead trades pieces to reach a won ending
            let balance = material(position);
            if balance >= 200 {
                return 5;
            }
            if balance >= 100 {
                return 3;
            }
            0
        }
        KNIGHT_OUTPOST => {
            if pieces(position, white, KNIGHT) != 0 && outposts(position, white) != 0 {
                return 3;
            }
            0
        }
        CENTER => {
            if piece_count(position) >= 10 {
                return 2;
            }
            0
        }
        DEVELOPMENT => match undeveloped(position, white) {
            0 => 0,
            1 => 2,
            _ => 6,
        },
        QUEENSIDE_PUSH => {
            let wing = file_of(0) | file_of(1) | file_of(2);
            if own_king >= 4 && developed && piece_count(position) >= 6 && own_pawns & wing != 0 {
                return 2;
            }
            0
        }
        KING_ACTIVITY => {
            if position.by_kind[QUEEN as usize] == 0 && piece_count(position) <= 4 {
                return 6;
            }
            0
        }
        _ => 0,
    }
}

/// Return how well the move serves the plan: 0 for a move the plan has no use for.
pub fn plan_score(plan: usize, position: &Position, mv: Move) -> i32 {
    let white = position.white;
    let start = move_start(mv);
    let target = move_target(mv);
    let kind = position.board[start] & 7;
    let victim = captured_kind(position, mv);
    let enemy_king = king_square(position, !white);
    let rank = rank_for(target, white);
    let own_pawns = pieces(position, white, PAWN);
    match plan {
        KING_ATTACK => {
            if kind == KING {
                return 0;
            }
            if kind == PAWN {
                // A pawn on the king's file or beside it opens lines toward the king
                return if (col(target) - col(enemy_king)).abs() <= 1 {
                    10
                } else {
                    0
                };
            }
            let mut score = 0;
            let gain = distance(start, enemy_king) - distance(target, enemy_king);
            if gain > 0 {
                score += 10 * gain;
            }
            if distance(target, enemy_king) <= 2 && distance(start, enemy_king) > 2 {
                score += 15;
            }
            if in_check(&make_move(position, mv), !white) {
                score += 15;
            }
            score
        }
        PAWN_STORM => {
            let near_king = (col(target) - col(enemy_king)).abs() <= 1;
            if kind == PAWN && near_king {
                return 20 + 5 * rank; // The further the pawn, the nearer the breakthrough
            }
            let fresh = col(start) != col(target);
            if kind == ROOK && near_king && fresh && own_pawns & file_of(col(target)) == 0 {
                return 15; // A rook behind the storm
            }
            0
        }
        PASSED_PAWN => {
            if kind == PAWN {
                if move_promotion(mv) != 0 {
                    return 90;
                }
                if is_passed(&make_move(position, mv), target, white) {
                    return 30 + 5 * rank;
                }
                return 0;
            }
            let mut score = 0;
            let mut pawns = own_pawns;
            while pawns != 0 {
                let pawn = pawns.trailing_zeros() as usize;
                pawns &= pawns - 1;
                if !is_passed(position, pawn, white) {
                    continue;
                }
                // A rook belongs behind the passed pawn, and the king beside it
                let behind = col(target) == col(pawn) && rank < rank_for(pawn, white);
                if kind == ROOK && behind && col(start) != col(pawn) {
                    score = score.max(25);
                }
                if kind == KING && distance(target, pawn) < distance(start, pawn) {
                    score = score.max(10);
                }
            }
            score
        }
        OPEN_FILE => {
            if kind != ROOK && kind != QUEEN {
                return 0;
            }
            let file = file_of(col(target));
            let mut score = 0;
            if col(start) != col(target) && own_pawns & file == 0 {
                // A file with no pawn at all is open; one with an enemy pawn is half open
                score = if position.by_kind[PAWN as usize] & file == 0 {
                    30
                } else {
                    20
                };
                let heavy = pieces(position, white, ROOK) | pieces(position, white, QUEEN);
                if heavy & file & !(1u64 << start) != 0 {
                    score += 15; // Two heavy pieces on one file
                }
            }
            if rank == 7 && rank_for(start, white) != 7 {
                score += 20; // The seventh rank, where the enemy pawns start
            }
            if kind == QUEEN {
                score /= 2;
            }
            score
        }
        SIMPLIFY => {
            if victim == EMPTY || kind == PAWN || kind == KING {
                return 0;
            }
            let gain = PIECE_VALUES[victim as usize];
            let cost = PIECE_VALUES[kind as usize];
            if victim != PAWN && gain == cost {
                return 30 + gain / 20; // An even trade, worth more for a bigger piece
            }
            if gain > cost {
                return 20;
            }
            0
        }
        KNIGHT_OUTPOST => {
            if kind != KNIGHT {
                return 0;
            }
            let squares = outposts(position, white);
            if squares & (1u64 << target) != 0 {
                return 40;
            }
            // One jump away from an outpost, and not so before the move
            if KNIGHT_ATTACKS[target] & squares != 0 && KNIGHT_ATTACKS[start] & squares == 0 {
                return 15;
            }
            0
        }
        CENTER => {
            let middle =
                |square: usize| (3..=4).contains(&row(square)) && (3..=4).contains(&col(square));
            let wide =
                |square: usize| (2..=5).contains(&row(square)) && (2..=5).contains(&col(square));
            match kind {
                PAWN if middle(target) => 30,
                PAWN if wide(target) && (3..=4).contains(&row(target)) => 15,
                KNIGHT | BISHOP if middle(target) && !middle(start) => 20,
                KNIGHT | BISHOP if wide(target) && !wide(start) => 15,
                ROOK if (3..=4).contains(&col(target)) && !(3..=4).contains(&col(start)) => 10,
                QUEEN if wide(target) && !wide(start) => 5,
                _ => 0,
            }
        }
        DEVELOPMENT => {
            let home = rank_for(start, white) == 1;
            let middle_file = |square: usize| (3..=4).contains(&col(square));
            if (kind == KNIGHT || kind == BISHOP) && home && rank > 1 {
                return 30;
            }
            if kind == KING && (col(start) - col(target)).abs() == 2 {
                return 40; // Castling
            }
            if kind == PAWN && rank_for(start, white) == 2 && middle_file(start) {
                return 15; // A center pawn lets the bishops out
            }
            if kind == ROOK && home && rank == 1 && middle_file(target) && !middle_file(start) {
                return 10;
            }
            0
        }
        QUEENSIDE_PUSH => {
            if col(target) > 2 {
                return 0;
            }
            if kind == PAWN {
                return 20 + 5 * rank;
            }
            if kind == ROOK && col(start) > 2 {
                return 10;
            }
            0
        }
        KING_ACTIVITY => {
            if kind != KING {
                return 0;
            }
            let mut score = 0;
            let gain = center_distance(start) - center_distance(target);
            if gain > 0 {
                score += 20 * gain;
            }
            if nearest_pawn(position, target) < nearest_pawn(position, start) {
                score += 10;
            }
            score
        }
        _ => 0,
    }
}
