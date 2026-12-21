"""board.py

The position, the starting position, and the names of squares and moves.

The board is a list of 64 numbers, one per square. Row 0 is rank 8 and
column 0 is file a, and square number row * 8 + col names a square: a8
is 0, h8 is 7, a1 is 56, and h1 is 63. A piece is its kind, from 1 for
a pawn to 6 for a king, plus 8 if it is White, so a White knight is 10
and a Black knight is 2. piece & 7 gives the kind, and 0 is an empty
square.

A position is the tuple (board, white, castling, en_passant, halfmove):
the board, True when White is to move, the castling rights as four
bits, the square a pawn just skipped over or -1, and the moves since
the last capture or pawn move.
"""

EMPTY, PAWN, KNIGHT, BISHOP, ROOK, QUEEN, KING = range(7)  # Piece kinds
WHITE = 8  # Added to the kind of a White piece
MATE_SCORE = 100_000  # Larger than any material count

Position = tuple[list[int], bool, int, int, int]
Move = tuple[int, int, int]  # (from square, to square, promotion or 0)

# The starting position. Every engine can share this code
# Row 0 is rank 8 and column 0 is file a. Both sides use the same back rank.
BACK_RANK = [ROOK, KNIGHT, BISHOP, QUEEN, KING, BISHOP, KNIGHT, ROOK]
# [PAWN] * 8 is a list of eight pawns while [EMPTY] * 32 is a list of 32 empty squares.
# The starting board is the Black back rank, the Black pawns,
# 32 empty squares, the White pawns, and the White back rank.
START_BOARD = BACK_RANK + [PAWN] * 8 + [EMPTY] * 32 + [WHITE + PAWN] * 8
# The White pieces are the same as the Black pieces, but with WHITE added to the kind.
for kind in BACK_RANK:
    START_BOARD.append(WHITE + kind)
# True = White moves first
# 15 =  All four castling rights: 1 + 2 for White, 4 + 8 for Black
# -1 = No pawn has just moved two squares
# 0 = No moves yet toward the fifty-move rule
START_POSITION = (START_BOARD, True, 15, -1, 0)


def is_own(piece: int, white: bool) -> bool:
    """Return True if the piece belongs to White (white is True) or Black."""
    return piece > WHITE if white else EMPTY < piece < WHITE


def position_key(position: Position) -> int:
    """Return a number that names the position, for the table and repetitions."""
    return hash((tuple(position[0]), position[1], position[2], position[3]))


def parse_square(text: str) -> int:
    """Return the square that text such as "e2" names."""
    # text[0] is the file letter and text[1] is the rank digit.
    # Row 0 is rank 8, so the ranks are listed from 8 down to 1: the position
    # of "2" in "87654321" is 6, so rank 2 is row 6.
    # The position of "e" in "abcdefgh" is 4, so file e is column 4.
    # Each row holds 8 squares, so e2 is square 6 * 8 + 4 = 52.
    return "87654321".index(text[1]) * 8 + "abcdefgh".index(text[0])


def square_name(square: int) -> str:
    """Return the name of a square, such as "e2"."""
    # This undoes parse_square(). For square 52, the remainder 52 % 8 = 4 is the
    # column, and letter 4 of "abcdefgh" is "e". The whole-number division
    # 52 // 8 = 6 is the row, and digit 6 of "87654321" is "2".
    return "abcdefgh"[square % 8] + "87654321"[square // 8]


def parse_fen(fields: list[str]) -> Position:
    """
    Return the position that the fields of a FEN record describe.

    FEN (Forsyth-Edwards Notation) writes a position as six fields, such as
    "8/8/8/4k3/8/8/4P3/4K3 w - - 0 1": the pieces from a8 to h1, the side
    to move, the castling rights, the en passant square, and two move counts.

    Parameters
    ----------
    fields : list[str]
        The six fields of the FEN record, in order.

    Returns
    -------
    Position
        The position the fields describe, in the same form as START_POSITION.
    """
    board = []
    # The pieces run from a8 to h1, the same order as squares 0 to 63. A
    # digit counts empty squares, such as "8" for an empty rank, and "/"
    # ends a rank
    for letter in fields[0]:
        if letter.isdigit():
            board += [EMPTY] * int(letter)
        elif letter != "/":
            # The letter's place in ".pnbrqk" is the kind of piece, and an
            # upper-case letter is a White piece: "N" is WHITE + KNIGHT, 10
            kind = ".pnbrqk".index(letter.lower())
            board.append(WHITE + kind if letter.isupper() else kind)
    # "KQkq" lists all four rights. A letter's place in "KQkq" picks its bit:
    # "K" is 2 ** 0 = 1, "Q" is 2 ** 1 = 2, "k" is 4, and "q" is 8. A "-"
    # means no side can castle
    castling = 0
    for letter in fields[2]:
        if letter in "KQkq":
            castling += 2 ** "KQkq".index(letter)
    # fields[3] is the square a pawn just skipped over, or "-" for none
    en_passant = -1 if fields[3] == "-" else parse_square(fields[3])
    # fields[1] is "w" when White is to move, and fields[4] counts the moves
    # since the last capture or pawn move, for the fifty-move rule
    return (board, fields[1] == "w", castling, en_passant, int(fields[4]))


def move_text(move: Move) -> str:
    """
    Return the UCI text of a move, such as "e7e8q". The promotion
    letter's place in ".pnbrqk" is the kind of piece.
    """
    # A move is a tuple of three slots: move[0] is the from square,
    # move[1] the to square, move[2] the promotion
    text = square_name(move[0]) + square_name(move[1])
    if move[2]:
        # move[2] is 0 with no promotion, else a piece kind (2 knight to
        # 5 queen), which picks its letter: ".pnbrqk"[5] is "q". The "."
        # fills slot 0, EMPTY
        text += ".pnbrqk"[move[2]]
    return text
