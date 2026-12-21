//! Talk to a chess GUI such as Lucas Chess through the Universal Chess Interface (UCI).
//! The GUI sends one command per line, and the engine answers each one. Besides what
//! Lucas Chess sends, "position fen", "go depth", "go perft", "eval", and
//! "planscores" serve the workshop designer's checks. The engine asks no tablebase,
//! and it plays from its opening book only when the OpeningBook option is on: both
//! give best moves.

mod attacks;
mod board;
mod diagnostics;
mod evaluation;
mod exchange;
mod make_move;
mod move_generation;
mod opening_book;
mod plans;
mod search;
mod search_control;
mod table_metrics;
mod transposition_table;

use std::io::Write;
use std::time::Instant;

use attacks::in_check;
use board::{EMPTY, Move, NO_MOVE, Position, move_target, move_text, new_move, parse_square};
use evaluation::evaluate;
use make_move::make_move;
use move_generation::{MoveList, generate_moves};
use opening_book::{BookLine, book_moves, load_book};
use plans::{PLAN_COUNT, PLAN_NAMES, plan_score, plan_weight};
use search::{CANDIDATES, Search, captured_kind};
use search_control::{Mode, PonderCredit};

const HIT_GAP: f64 = 2.0; // Maximum seconds between a stopped ponder and its matching go

struct Pondered {
    position_words: Vec<String>,
    credit: PonderCredit,
    ended: Instant,
}

const STACK_BYTES: usize = 64 * 1024 * 1024; // Room for the deepest search

/// Return the number after a word of "go", such as wtime, or 0.
fn read_number(words: &[&str], name: &str) -> i64 {
    for i in 0..words.len().saturating_sub(1) {
        if words[i] == name {
            return words[i + 1].parse().unwrap_or(0);
        }
    }
    0
}

/// Return the move that UCI text such as "e7e8q" names.
fn parse_move(text: &str) -> Move {
    let promotion = text
        .chars()
        .nth(4)
        .and_then(|letter| ".pnbrqk".find(letter))
        .unwrap_or(0) as u8;
    new_move(
        parse_square(&text[0..2]),
        parse_square(&text[2..4]),
        promotion,
    )
}

/// Count the leaf positions of the legal move tree.
fn perft(position: &Position, depth: u32) -> u64 {
    if depth == 0 {
        return 1;
    }
    let mut list = MoveList::new();
    generate_moves(position, &mut list);
    let mut count = 0;
    for &mut mv in list.as_mut_slice() {
        let child = make_move(position, mv);
        if !in_check(&child, position.white) {
            count += perft(&child, depth - 1);
        }
    }
    count
}

/// Return the preferred legal move, or a legal fallback after an immediate stop.
fn legal_choice(position: &Position, preferred: Move) -> Move {
    let mut first = NO_MOVE;
    let mut list = MoveList::new();
    generate_moves(position, &mut list);
    for &mut mv in list.as_mut_slice() {
        if !in_check(&make_move(position, mv), position.white) {
            if mv == preferred {
                return mv;
            }
            if first == NO_MOVE {
                first = mv;
            }
        }
    }
    first
}

/// Return a legal move from the opening book, or NO_MOVE.
fn legal_book_move(book: &[BookLine], position: &Position, played: &[&str]) -> Move {
    let mut list = MoveList::new();
    generate_moves(position, &mut list);
    for text in book_moves(book, played, position.white) {
        for &mut mv in list.as_mut_slice() {
            if move_text(mv) == text && !in_check(&make_move(position, mv), position.white) {
                return mv;
            }
        }
    }
    NO_MOVE
}

fn run() {
    let book = load_book();
    let mut book_enabled = false; // The OpeningBook option
    let mut played: Vec<String> = Vec::new(); // The moves of a game from the start
    let mut use_book = true; // True while the game started from the starting position
    let mut use_ponder = false;
    let mut ponder_diagnostics = false;
    let mut pondered: Option<Pondered> = None;
    let mut position_words = vec!["position".to_string(), "startpos".to_string()];
    let mut search = Search::new();
    let mut position = Position::start();
    let mut game_history: Vec<u64> = Vec::new(); // The keys of the positions before this one
    // The position before the last move, its history, and the last move: a ponder
    // request searches there, so every reply the opponent can choose is prepared
    let mut before_reply: Option<(Position, Vec<u64>, Move)> = None;
    let mut out = std::io::stdout();

    loop {
        let line = search.control.next_command();
        let words: Vec<&str> = line.split_whitespace().collect();
        if words.is_empty() {
            continue;
        }
        match words[0] {
            "uci" => {
                let _ = writeln!(out, "id name Niram");
                let _ = writeln!(out, "option name Ponder type check default false");
                let _ = writeln!(
                    out,
                    "option name SearchDiagnostics type check default false"
                );
                let _ = writeln!(
                    out,
                    "option name PonderDiagnostics type check default false"
                );
                let _ = writeln!(
                    out,
                    "option name ChoiceDiagnostics type check default false"
                );
                let _ = writeln!(
                    out,
                    "option name LesserPercent type spin default 33 min 0 max 100"
                );
                let _ = writeln!(
                    out,
                    "option name LesserRank type spin default 3 min 2 max 3"
                );
                let _ = writeln!(
                    out,
                    "option name LesserMargin type spin default 400 min 0 max 200000"
                );
                let _ = writeln!(out, "option name OneMoveCheck type check default true");
                let _ = writeln!(out, "option name UsePlans type check default true");
                let _ = writeln!(out, "option name OpeningBook type check default false");
                let _ = writeln!(
                    out,
                    "option name Seed type spin default 0 min 0 max 1000000000"
                );
                let mut plans = String::from("option name Plan type combo default Auto var Auto");
                for name in PLAN_NAMES {
                    plans.push_str(" var ");
                    plans.push_str(name);
                }
                let _ = writeln!(out, "{plans}");
                let _ = writeln!(out, "uciok");
            }
            "setoption" => {
                pondered = None;
                if words.len() == 5 && words[1] == "name" && words[3] == "value" {
                    let enabled = words[4].eq_ignore_ascii_case("true");
                    match words[2].to_ascii_lowercase().as_str() {
                        "ponder" => use_ponder = enabled,
                        "choicediagnostics" => search.report_choice = enabled,
                        "ponderdiagnostics" => {
                            ponder_diagnostics = enabled;
                            diagnostics::PONDER_ENABLED
                                .store(enabled, std::sync::atomic::Ordering::Relaxed);
                        }
                        "searchdiagnostics" => diagnostics::SEARCH_ENABLED
                            .store(enabled, std::sync::atomic::Ordering::Relaxed),
                        "lesserpercent" => {
                            if let Ok(percent) = words[4].parse::<u64>() {
                                search.lesser_percent = percent.min(100);
                            }
                        }
                        "lesserrank" => {
                            if let Ok(rank) = words[4].parse::<usize>() {
                                search.lesser_rank = rank.clamp(2, 3);
                            }
                        }
                        // 200,000 covers the gap between giving mate and being mated
                        "lessermargin" => {
                            if let Ok(margin) = words[4].parse::<i32>() {
                                search.lesser_margin = margin.clamp(0, 200_000);
                            }
                        }
                        "onemovecheck" => search.one_move_check = enabled,
                        "useplans" => search.use_plans = enabled,
                        "openingbook" => book_enabled = enabled,
                        // Seed 0 keeps the random numbers the clock started
                        "seed" => {
                            if let Ok(seed) = words[4].parse::<u64>()
                                && seed > 0
                            {
                                search.seed(seed);
                            }
                        }
                        // Any word that names no plan, such as Auto, frees the choice
                        "plan" => {
                            search.forced_plan = PLAN_NAMES
                                .iter()
                                .position(|name| name.eq_ignore_ascii_case(words[4]));
                        }
                        _ => {}
                    }
                }
            }
            "ucinewgame" => {
                pondered = None;
                position_words = vec!["position".to_string(), "startpos".to_string()];
                position = Position::start();
                played.clear();
                game_history.clear();
                search.forget_plan();
            }
            "isready" => {
                let _ = writeln!(out, "readyok");
            }
            "position" => {
                position_words = words.iter().map(|word| (*word).to_string()).collect();
                // "position startpos moves e2e4 e7e5" or "position fen ... moves e2e4"
                let moves_at = words.iter().position(|word| *word == "moves");
                use_book = words.get(1) == Some(&"startpos");
                position = if use_book {
                    Position::start()
                } else {
                    Position::from_fen(&words[2..moves_at.unwrap_or(words.len())])
                };
                played.clear();
                game_history.clear();
                before_reply = None;
                if let Some(at) = moves_at {
                    for text in &words[at + 1..] {
                        before_reply = Some((position, game_history.clone(), parse_move(text)));
                        game_history.push(position.key);
                        position = make_move(&position, parse_move(text));
                        played.push((*text).to_string());
                    }
                }
            }
            "go" => {
                let previous_ponder = pondered.take();
                if words.contains(&"perft") {
                    let count = perft(&position, read_number(&words, "perft") as u32);
                    let _ = writeln!(out, "perft {count}");
                    continue;
                }
                let depth_limit = if words.contains(&"depth") {
                    Some(read_number(&words, "depth") as i32)
                } else {
                    None
                };
                let white = position.white;
                let clock_left = read_number(&words, if white { "wtime" } else { "btime" }) as f64;
                let increment = read_number(&words, if white { "winc" } else { "binc" }) as f64;
                // Plan a thirtieth of the clock plus half the increment, and never more
                // than three times that or a fifth of the clock
                let mut seconds = 2.0;
                let mut longest = 2.0;
                if clock_left > 0.0 {
                    seconds = (clock_left / 30.0 + increment / 2.0) / 1000.0;
                    longest = (3.0 * seconds).min(clock_left / 5000.0);
                }
                if words.contains(&"movetime") {
                    seconds = read_number(&words, "movetime") as f64 / 1000.0;
                    longest = seconds;
                }
                let mode = if words.contains(&"ponder") {
                    Mode::Ponder
                } else if words.contains(&"infinite") {
                    Mode::Infinite
                } else {
                    Mode::Normal
                };
                search.control.begin(
                    mode,
                    if depth_limit.is_some() {
                        f64::INFINITY
                    } else {
                        longest
                    },
                );
                // A hit may spend extra time only from a clock with a minute in hand
                search.control.can_reinvest =
                    clock_left >= 60_000.0 && !words.contains(&"movetime");
                if let Some(last) = previous_ponder
                    && mode == Mode::Normal
                    && depth_limit.is_none()
                    && last.position_words == position_words
                    && last.ended.elapsed().as_secs_f64() < HIT_GAP
                {
                    search.control.credit_ponder(last.credit);
                }
                search.control.log_search(&format!(
                    "begin key={:016x} side={} history_len={} planned_ms={:.1} hard_ms={:.1} command={line}",
                    position.key, if white { "white" } else { "black" },
                    game_history.len(), seconds * 1000.0, longest * 1000.0
                ));
                // Remember where the opponent captured on its last move, so the search
                // can take back there with its best move
                search.retake_square = None;
                if let Some((before, _, reply)) = &before_reply
                    && captured_kind(before, *reply) != EMPTY
                {
                    search.retake_square = Some(move_target(*reply));
                }
                let started = Instant::now();
                let mut mv = NO_MOVE;
                // A book move also answers a ponder request and a hit: the engine
                // then waits for the hit or stop without searching
                if book_enabled && use_book && depth_limit.is_none() && mode != Mode::Infinite {
                    let texts: Vec<&str> = played.iter().map(String::as_str).collect();
                    mv = legal_book_move(&book, &position, &texts);
                    if mv != NO_MOVE {
                        search.control.source = "book";
                    }
                }
                let mut premove = false;
                if mv == NO_MOVE
                    && mode == Mode::Ponder
                    && depth_limit.is_none()
                    && let Some((before, before_history, reply)) = &before_reply
                {
                    // Ponder on the position before the predicted reply. The table
                    // then holds a search of every reply, not just the predicted one.
                    premove = true;
                    search.control.stop_on_hit = true;
                    // The opponent's position gets an ordinary search for its best move
                    search.choice = 1;
                    search.think(before, before_history, seconds, longest, None);
                    search.choice = CANDIDATES;
                    search.control.wait();
                    if search.control.mode == Mode::Normal {
                        // A hit: search the position the reply reached on our own
                        // clock, starting from the prepared table
                        search.control.continue_after_hit();
                        mv = search.think(&position, &game_history, seconds, longest, None);
                    } else {
                        mv = search.ponder_reply(before, *reply);
                    }
                }
                if mv == NO_MOVE && !premove {
                    let elapsed = started.elapsed().as_secs_f64();
                    mv = search.think(
                        &position,
                        &game_history,
                        (seconds - elapsed).max(0.0),
                        (longest - elapsed).max(0.0),
                        depth_limit,
                    );
                }
                mv = legal_choice(&position, mv);
                search.control.wait();
                if let Some(mut credit) = search.control.ponder_credit() {
                    // The position before the reply searched one ply more than its
                    // children, so a matching go recovers one depth less
                    if premove {
                        credit.depth = (credit.depth - 1).max(1);
                        credit.score = None;
                        credit.deteriorating = false;
                        credit.unstable = false;
                    }
                    pondered = Some(Pondered {
                        position_words: position_words.clone(),
                        credit,
                        ended: Instant::now(),
                    });
                }
                if ponder_diagnostics {
                    search.control.report();
                }
                // With no legal move (checkmate or stalemate) UCI says "0000"
                let mut text = if mv == NO_MOVE {
                    "0000".to_string()
                } else {
                    move_text(mv)
                };
                if use_ponder && mv != NO_MOVE {
                    let mut reply = search.ponder_reply(&position, mv);
                    let child = make_move(&position, mv);
                    if reply == NO_MOVE && book_enabled && use_book {
                        let mut continuation = played.clone();
                        continuation.push(move_text(mv));
                        let texts: Vec<&str> = continuation.iter().map(String::as_str).collect();
                        reply = legal_book_move(&book, &child, &texts);
                    }
                    reply = legal_choice(&child, reply);
                    if reply != NO_MOVE {
                        text.push_str(&format!(" ponder {}", move_text(reply)));
                    }
                }
                search.control.log_search(&format!(
                    "> bestmove {text} source={}",
                    search.control.source
                ));
                diagnostics::ponder_log(&format!(
                    "> bestmove {text} source={}",
                    search.control.source
                ));
                let _ = writeln!(out, "bestmove {text}");
                let _ = out.flush();
            }
            // The designer's check of the plans: each plan's weight in this position
            // and its score for every legal move that it favors
            "planscores" => {
                let mut list = MoveList::new();
                generate_moves(&position, &mut list);
                for plan in 0..PLAN_COUNT {
                    let weight = plan_weight(plan, &position);
                    let mut text = format!("planscores {} weight {weight}", PLAN_NAMES[plan]);
                    for &mut mv in list.as_mut_slice() {
                        if in_check(&make_move(&position, mv), position.white) {
                            continue;
                        }
                        let fit = plan_score(plan, &position, mv);
                        if fit != 0 {
                            text.push_str(&format!(" {}={fit}", move_text(mv)));
                        }
                    }
                    let _ = writeln!(out, "{text}");
                }
                let _ = writeln!(out, "planscores done");
            }
            "eval" => {
                let _ = writeln!(out, "eval {}", evaluate(&position));
            }
            "quit" => break,
            _ => {}
        }
        let _ = out.flush();
    }
}

fn main() {
    // A panic must not leave the GUI waiting for a move forever: report the
    // error, answer the pending "go", and end the process. Only the first
    // panicking thread answers; any other waits in call_once until the process
    // ends, so the GUI sees one bestmove
    std::panic::set_hook(Box::new(|info| {
        static ANSWER: std::sync::Once = std::sync::Once::new();
        ANSWER.call_once(|| {
            println!("info string error {info}");
            println!("bestmove 0000");
            std::process::exit(1);
        });
    }));
    // The search calls itself once per ply, so it runs on a thread with a large stack
    let worker = std::thread::Builder::new()
        .stack_size(STACK_BYTES)
        .spawn(run);
    if let Ok(handle) = worker {
        let _ = handle.join();
    }
}
