"""
Every command that is one character: its character and its class. Lowercase Greek is a letter
(italic, as TeX sets it); uppercase Greek is upright.
"""
const MATH_SYMBOLS = Dict{String,Tuple{Char,AtomClass}}(
    # Greek
    "alpha" => ('α', ORD), "beta" => ('β', ORD), "gamma" => ('γ', ORD), "delta" => ('δ', ORD),
    "epsilon" => ('ϵ', ORD), "varepsilon" => ('ε', ORD), "zeta" => ('ζ', ORD), "eta" => ('η', ORD),
    "theta" => ('θ', ORD), "vartheta" => ('ϑ', ORD), "iota" => ('ι', ORD), "kappa" => ('κ', ORD),
    "varkappa" => ('ϰ', ORD),
    "lambda" => ('λ', ORD), "mu" => ('μ', ORD), "nu" => ('ν', ORD), "xi" => ('ξ', ORD),
    "omicron" => ('ο', ORD), "pi" => ('π', ORD), "varpi" => ('ϖ', ORD), "rho" => ('ρ', ORD),
    "varrho" => ('ϱ', ORD), "sigma" => ('σ', ORD), "varsigma" => ('ς', ORD), "tau" => ('τ', ORD),
    "upsilon" => ('υ', ORD), "phi" => ('ϕ', ORD), "varphi" => ('φ', ORD), "chi" => ('χ', ORD),
    "psi" => ('ψ', ORD), "omega" => ('ω', ORD),
    "Gamma" => ('Γ', ORD), "Delta" => ('Δ', ORD), "Theta" => ('Θ', ORD), "Lambda" => ('Λ', ORD),
    "Xi" => ('Ξ', ORD), "Pi" => ('Π', ORD), "Sigma" => ('Σ', ORD), "Upsilon" => ('Υ', ORD),
    "Phi" => ('Φ', ORD), "Psi" => ('Ψ', ORD), "Omega" => ('Ω', ORD),
    # Ordinary symbols
    "infty" => ('∞', ORD), "partial" => ('∂', ORD), "nabla" => ('∇', ORD), "forall" => ('∀', ORD),
    "exists" => ('∃', ORD), "nexists" => ('∄', ORD), "emptyset" => ('∅', ORD), "varnothing" => ('∅', ORD),
    "neg" => ('¬', ORD), "lnot" => ('¬', ORD), "aleph" => ('ℵ', ORD), "beth" => ('ℶ', ORD),
    "hbar" => ('ℏ', ORD), "hslash" => ('ℏ', ORD), "ell" => ('ℓ', ORD), "wp" => ('℘', ORD),
    "Re" => ('ℜ', ORD), "Im" => ('ℑ', ORD), "angle" => ('∠', ORD), "measuredangle" => ('∡', ORD),
    "triangle" => ('△', ORD), "prime" => ('′', ORD), "top" => ('⊤', ORD), "bot" => ('⊥', ORD),
    "flat" => ('♭', ORD), "natural" => ('♮', ORD), "sharp" => ('♯', ORD), "clubsuit" => ('♣', ORD),
    "diamondsuit" => ('♢', ORD), "heartsuit" => ('♡', ORD), "spadesuit" => ('♠', ORD),
    "surd" => ('√', ORD), "checkmark" => ('✓', ORD), "degree" => ('°', ORD), "circ" => ('∘', BIN),
    "ldots" => ('…', INNER), "dots" => ('…', INNER), "cdots" => ('⋯', INNER), "vdots" => ('⋮', ORD),
    "ddots" => ('⋱', INNER), "dotsc" => ('…', INNER), "dotsb" => ('⋯', INNER),
    "imath" => ('ı', ORD), "jmath" => ('ȷ', ORD), "backslash" => ('\\', ORD), "vert" => ('|', ORD),
    "Vert" => ('‖', ORD), "|" => ('‖', ORD), "%" => ('%', ORD), "\$" => ('$', ORD), "#" => ('#', ORD),
    "&" => ('&', ORD), "_" => ('_', ORD), "S" => ('§', ORD), "P" => ('¶', ORD), "dagger" => ('†', BIN),
    "ddagger" => ('‡', BIN), "complement" => ('∁', ORD), "mho" => ('℧', ORD), "Box" => ('□', ORD),
    "square" => ('□', ORD), "blacksquare" => ('■', ORD), "lozenge" => ('◊', ORD), "star" => ('⋆', BIN),
    # Binary operators
    "pm" => ('±', BIN), "mp" => ('∓', BIN), "times" => ('×', BIN), "div" => ('÷', BIN),
    "cdot" => ('⋅', BIN), "ast" => ('∗', BIN), "bullet" => ('∙', BIN), "oplus" => ('⊕', BIN),
    "ominus" => ('⊖', BIN), "otimes" => ('⊗', BIN), "oslash" => ('⊘', BIN), "odot" => ('⊙', BIN),
    "cup" => ('∪', BIN), "cap" => ('∩', BIN), "sqcup" => ('⊔', BIN), "sqcap" => ('⊓', BIN),
    "vee" => ('∨', BIN), "wedge" => ('∧', BIN), "lor" => ('∨', BIN), "land" => ('∧', BIN),
    "setminus" => ('∖', BIN), "smallsetminus" => ('∖', BIN), "wr" => ('≀', BIN), "amalg" => ('⨿', BIN),
    "uplus" => ('⊎', BIN), "triangleleft" => ('◁', BIN), "triangleright" => ('▷', BIN),
    "bigtriangleup" => ('△', BIN), "bigtriangledown" => ('▽', BIN), "diamond" => ('⋄', BIN),
    "bigcirc" => ('◯', BIN), "ltimes" => ('⋉', BIN), "rtimes" => ('⋊', BIN), "boxplus" => ('⊞', BIN),
    "boxtimes" => ('⊠', BIN), "boxminus" => ('⊟', BIN), "boxdot" => ('⊡', BIN),
    # Relations
    "leq" => ('≤', REL), "le" => ('≤', REL), "geq" => ('≥', REL), "ge" => ('≥', REL),
    "neq" => ('≠', REL), "ne" => ('≠', REL), "equiv" => ('≡', REL), "approx" => ('≈', REL),
    "cong" => ('≅', REL), "sim" => ('∼', REL), "simeq" => ('≃', REL), "propto" => ('∝', REL),
    "ll" => ('≪', REL), "gg" => ('≫', REL), "subset" => ('⊂', REL), "supset" => ('⊃', REL),
    "subseteq" => ('⊆', REL), "supseteq" => ('⊇', REL), "subsetneq" => ('⊊', REL), "supsetneq" => ('⊋', REL),
    "in" => ('∈', REL), "ni" => ('∋', REL), "notin" => ('∉', REL), "owns" => ('∋', REL),
    "perp" => ('⊥', REL), "parallel" => ('∥', REL), "nparallel" => ('∦', REL), "mid" => ('∣', REL),
    "nmid" => ('∤', REL), "models" => ('⊨', REL), "vdash" => ('⊢', REL), "dashv" => ('⊣', REL),
    "prec" => ('≺', REL), "succ" => ('≻', REL), "preceq" => ('⪯', REL), "succeq" => ('⪰', REL),
    "asymp" => ('≍', REL), "doteq" => ('≐', REL), "coloneqq" => ('≔', REL), "eqqcolon" => ('≕', REL),
    "triangleq" => ('≜', REL), "lesssim" => ('≲', REL), "gtrsim" => ('≳', REL), "leqslant" => ('⩽', REL),
    "geqslant" => ('⩾', REL), "nless" => ('≮', REL), "ngtr" => ('≯', REL), "nleq" => ('≰', REL),
    "ngeq" => ('≱', REL), "sqsubseteq" => ('⊑', REL), "sqsupseteq" => ('⊒', REL), "smile" => ('⌣', REL),
    "frown" => ('⌢', REL), "bowtie" => ('⋈', REL), "approxeq" => ('≊', REL), "nsim" => ('≁', REL),
    "ncong" => ('≇', REL), "lll" => ('⋘', REL), "ggg" => ('⋙', REL), "therefore" => ('∴', REL),
    "because" => ('∵', REL), "colon" => (':', PUNCT),
    # Arrows (relations)
    "leftarrow" => ('←', REL), "gets" => ('←', REL), "rightarrow" => ('→', REL), "to" => ('→', REL),
    "leftrightarrow" => ('↔', REL), "Leftarrow" => ('⇐', REL), "Rightarrow" => ('⇒', REL),
    "Leftrightarrow" => ('⇔', REL), "implies" => ('⟹', REL), "impliedby" => ('⟸', REL), "iff" => ('⟺', REL),
    "mapsto" => ('↦', REL), "longrightarrow" => ('⟶', REL), "longleftarrow" => ('⟵', REL),
    "longleftrightarrow" => ('⟷', REL), "Longrightarrow" => ('⟹', REL), "Longleftarrow" => ('⟸', REL),
    "Longleftrightarrow" => ('⟺', REL), "longmapsto" => ('⟼', REL), "uparrow" => ('↑', REL),
    "downarrow" => ('↓', REL), "updownarrow" => ('↕', REL), "Uparrow" => ('⇑', REL),
    "Downarrow" => ('⇓', REL), "Updownarrow" => ('⇕', REL), "nearrow" => ('↗', REL),
    "searrow" => ('↘', REL), "swarrow" => ('↙', REL), "nwarrow" => ('↖', REL),
    "hookrightarrow" => ('↪', REL), "hookleftarrow" => ('↩', REL), "rightleftharpoons" => ('⇌', REL),
    "leftrightharpoons" => ('⇋', REL), "leftharpoonup" => ('↼', REL), "rightharpoonup" => ('⇀', REL),
    "leftharpoondown" => ('↽', REL), "rightharpoondown" => ('⇁', REL), "rightrightarrows" => ('⇉', REL),
    "leftleftarrows" => ('⇇', REL), "twoheadrightarrow" => ('↠', REL), "rightsquigarrow" => ('⇝', REL),
    # Delimiters
    "langle" => ('⟨', OPEN), "rangle" => ('⟩', CLOSE), "lfloor" => ('⌊', OPEN), "rfloor" => ('⌋', CLOSE),
    "lceil" => ('⌈', OPEN), "rceil" => ('⌉', CLOSE), "lvert" => ('|', OPEN), "rvert" => ('|', CLOSE),
    "lVert" => ('‖', OPEN), "rVert" => ('‖', CLOSE), "{" => ('{', OPEN), "}" => ('}', CLOSE),
    "lbrace" => ('{', OPEN), "rbrace" => ('}', CLOSE), "lbrack" => ('[', OPEN), "rbrack" => (']', CLOSE),
    "lgroup" => ('⟮', OPEN), "rgroup" => ('⟯', CLOSE), "llbracket" => ('⟦', OPEN), "rrbracket" => ('⟧', CLOSE),
)

"""The large operators: drawn larger in display style, their limits above and below there."""
const MATH_LARGE_OPERATORS = Dict{String,Char}(
    "sum" => '∑', "prod" => '∏', "coprod" => '∐', "int" => '∫', "iint" => '∬', "iiint" => '∭',
    "oint" => '∮', "oiint" => '∯', "bigcup" => '⋃', "bigcap" => '⋂', "bigvee" => '⋁', "bigwedge" => '⋀',
    "bigoplus" => '⨁', "bigotimes" => '⨂', "bigodot" => '⨀', "biguplus" => '⨄', "bigsqcup" => '⨆',
)

"""Integrals keep their limits beside them, even in display style."""
is_integral(c::Char)::Bool = c in ('∫', '∬', '∭', '∮', '∯')

"""Named operators set upright; those in `MATH_LIMIT_OPERATORS` take limits below in display style."""
const MATH_NAMED_OPERATORS = Set{String}([
    "sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh",
    "coth", "exp", "log", "ln", "lg", "deg", "det", "dim", "gcd", "hom", "inf", "ker", "lim",
    "liminf", "limsup", "max", "min", "Pr", "sup", "arg", "sgn", "tr", "Tr", "rank", "diag", "erf",
    "argmax", "argmin", "Re", "Im",
])

const MATH_LIMIT_OPERATORS = Set{String}([
    "det", "gcd", "inf", "lim", "liminf", "limsup", "max", "min", "Pr", "sup", "argmax", "argmin",
])

"""How `liminf` and its kin are spelled when drawn."""
const MATH_OPERATOR_SPELLING = Dict{String,String}(
    "liminf" => "lim inf", "limsup" => "lim sup", "argmax" => "arg max", "argmin" => "arg min",
)

"""Accent commands and the kind of accent each draws."""
const MATH_ACCENTS = Dict{String,Symbol}(
    "hat" => :hat, "widehat" => :widehat, "tilde" => :tilde, "widetilde" => :widetilde, "bar" => :bar,
    "vec" => :vec, "dot" => :dot, "ddot" => :ddot, "dddot" => :dddot, "acute" => :acute,
    "grave" => :grave, "check" => :check, "widecheck" => :check, "breve" => :breve,
    "overline" => :overline, "underline" => :underline, "overbrace" => :overbrace,
    "underbrace" => :underbrace, "overrightarrow" => :overrightarrow, "overleftarrow" => :overleftarrow,
    "mathring" => :ring,
)

"""Commands that switch the alphabet of their argument, and the variant each selects."""
const MATH_FONT_COMMANDS = Dict{String,Symbol}(
    "mathrm" => :rm, "mathit" => :it, "mathbf" => :bf, "mathbb" => :bb, "mathcal" => :cal,
    "mathscr" => :cal, "mathfrak" => :frak, "mathsf" => :sf, "mathtt" => :tt, "boldsymbol" => :bfit,
    "bm" => :bfit, "mathnormal" => :normal, "Bbb" => :bb, "bold" => :bf,
)

"""Text commands: their argument is text, not math."""
const MATH_TEXT_COMMANDS = Dict{String,Symbol}(
    "text" => :rm, "textrm" => :rm, "mbox" => :rm, "textup" => :rm, "textnormal" => :rm,
    "textbf" => :bf, "textit" => :it, "textsf" => :sf, "texttt" => :tt,
)

"""Spacing commands and their width in em (an em being 18 mu)."""
const MATH_SPACES = Dict{String,Float32}(
    "," => 3 / 18, "thinspace" => 3 / 18, ":" => 4 / 18, ">" => 4 / 18, "medspace" => 4 / 18,
    ";" => 5 / 18, "thickspace" => 5 / 18, "!" => -3 / 18, "negthinspace" => -3 / 18,
    "negmedspace" => -4 / 18, "negthickspace" => -5 / 18, " " => 1 / 3, "quad" => 1.0f0,
    "qquad" => 2.0f0, "enspace" => 0.5f0,
)

"""`\\big` and its kin: the size (1–4) and the class each gives its delimiter."""
const MATH_BIG_COMMANDS = Dict{String,Tuple{Int,AtomClass}}(
    "big" => (1, ORD), "Big" => (2, ORD), "bigg" => (3, ORD), "Bigg" => (4, ORD),
    "bigl" => (1, OPEN), "Bigl" => (2, OPEN), "biggl" => (3, OPEN), "Biggl" => (4, OPEN),
    "bigr" => (1, CLOSE), "Bigr" => (2, CLOSE), "biggr" => (3, CLOSE), "Biggr" => (4, CLOSE),
    "bigm" => (1, REL), "Bigm" => (2, REL), "biggm" => (3, REL), "Biggm" => (4, REL),
)

"""Named colours `\\color` knows, beside `#rrggbb`."""
const MATH_COLORS = Dict{String,NTuple{4,Float32}}(
    "black" => (0, 0, 0, 1), "white" => (1, 1, 1, 1), "red" => (0.85, 0.15, 0.15, 1),
    "green" => (0.15, 0.6, 0.2, 1), "blue" => (0.2, 0.4, 0.9, 1), "orange" => (0.95, 0.55, 0.1, 1),
    "purple" => (0.6, 0.25, 0.75, 1), "gray" => (0.5, 0.5, 0.5, 1), "grey" => (0.5, 0.5, 0.5, 1),
    "cyan" => (0.1, 0.7, 0.8, 1), "magenta" => (0.85, 0.2, 0.7, 1), "yellow" => (0.9, 0.8, 0.1, 1),
    "brown" => (0.6, 0.4, 0.2, 1), "teal" => (0.0, 0.5, 0.5, 1),
)

# ── The class a character typed as itself has ───────────────────────────────

"""What a character written directly in a formula is: its class, and what it is drawn as."""
function math_char_class(c::Char)::Tuple{Char,AtomClass}
    c == '-' && return ('−', BIN)
    c == '*' && return ('∗', BIN)
    c in ('+', '±', '∓', '×', '÷', '⋅', '∘', '∪', '∩', '∧', '∨', '⊕', '⊗') && return (c, BIN)
    c in ('=', '<', '>', ':', '≤', '≥', '≠', '≈', '≡', '∼', '≃', '∝', '∈', '∉', '⊂', '⊃', '⊆', '⊇',
        '→', '←', '↔', '⇒', '⇐', '⇔', '↦') && return (c, REL)
    c in ('(', '[', '⟨', '⌊', '⌈') && return (c, OPEN)
    c in (')', ']', '⟩', '⌋', '⌉', '!', '?') && return (c, CLOSE)
    c in (',', ';') && return (c, PUNCT)
    c in ('∑', '∏', '∫', '∮', '⋃', '⋂') && return (c, OP)
    return (c, ORD)
end

# ── Mathematical alphabets ───────────────────────────────────────────────────

# Letters the Mathematical Alphanumeric Symbols block leaves out, because they were in Unicode
# already: the italic h is Planck's constant, ℝ is double-struck R, and so on.
const MATH_ALPHABET_HOLES = Dict{Tuple{Symbol,Char},Char}(
    (:it, 'h') => 'ℎ',
    (:bb, 'C') => 'ℂ', (:bb, 'H') => 'ℍ', (:bb, 'N') => 'ℕ', (:bb, 'P') => 'ℙ', (:bb, 'Q') => 'ℚ',
    (:bb, 'R') => 'ℝ', (:bb, 'Z') => 'ℤ',
    (:cal, 'B') => 'ℬ', (:cal, 'E') => 'ℰ', (:cal, 'F') => 'ℱ', (:cal, 'H') => 'ℋ', (:cal, 'I') => 'ℐ',
    (:cal, 'L') => 'ℒ', (:cal, 'M') => 'ℳ', (:cal, 'R') => 'ℛ', (:cal, 'e') => 'ℯ', (:cal, 'g') => 'ℊ',
    (:cal, 'o') => 'ℴ',
    (:frak, 'C') => 'ℭ', (:frak, 'H') => 'ℌ', (:frak, 'I') => 'ℑ', (:frak, 'R') => 'ℜ', (:frak, 'Z') => 'ℨ',
)

# First code point of each alphabet's capitals, small letters and digits (0 where there are none).
const MATH_ALPHABET_STARTS = Dict{Symbol,NTuple{3,UInt32}}(
    :bf => (0x1D400, 0x1D41A, 0x1D7CE),
    :it => (0x1D434, 0x1D44E, 0),
    :bfit => (0x1D468, 0x1D482, 0x1D7CE),
    :cal => (0x1D49C, 0x1D4B6, 0),
    :frak => (0x1D504, 0x1D51E, 0),
    :bb => (0x1D538, 0x1D552, 0x1D7D8),
    :sf => (0x1D5A0, 0x1D5BA, 0x1D7E2),
    :tt => (0x1D670, 0x1D68A, 0x1D7F6),
)

# Greek: italic and bold italic small letters α…ω, and the variant forms after them.
const GREEK_VARIANT_OFFSETS = Dict{Char,Int}('∂' => 25, 'ϵ' => 26, 'ϑ' => 27, 'ϰ' => 28, 'ϕ' => 29, 'ϱ' => 30, 'ϖ' => 31)
const GREEK_ITALIC_SMALL = 0x1D6FC
const GREEK_BOLD_ITALIC_SMALL = 0x1D736
const GREEK_BOLD_SMALL = 0x1D6C2
const GREEK_BOLD_CAPITAL = 0x1D6A8
const GREEK_BOLD_ITALIC_CAPITAL = 0x1D71C

"""
The character `c` is drawn as in alphabet `variant` — `𝑥` for an italic `x`, `ℝ` for `\\mathbb{R}`
— or `c` itself where the alphabet has no such letter. `:normal` is italic for Latin letters and
lowercase Greek, upright for everything else.
"""
function math_alphabet_char(c::Char, variant::Symbol)::Char
    variant === :normal && return is_math_letter(c) || is_small_greek(c) ? math_alphabet_char(c, :it) : c
    variant === :rm && return c
    hole = get(MATH_ALPHABET_HOLES, (variant, c), nothing)
    hole === nothing || return hole
    if is_small_greek(c) || haskey(GREEK_VARIANT_OFFSETS, c)
        offset = is_small_greek(c) ? Int(c) - Int('α') : GREEK_VARIANT_OFFSETS[c]
        variant === :it && return Char(GREEK_ITALIC_SMALL + offset)
        variant === :bfit && return Char(GREEK_BOLD_ITALIC_SMALL + offset)
        variant === :bf && return Char(GREEK_BOLD_SMALL + offset)
        return c
    end
    if 'Α' <= c <= 'Ω'
        variant === :bf && return Char(GREEK_BOLD_CAPITAL + Int(c) - Int('Α'))
        variant === :bfit && return Char(GREEK_BOLD_ITALIC_CAPITAL + Int(c) - Int('Α'))
        return c
    end
    starts = get(MATH_ALPHABET_STARTS, variant, nothing)
    starts === nothing && return c
    'A' <= c <= 'Z' && return Char(starts[1] + Int(c) - Int('A'))
    'a' <= c <= 'z' && return Char(starts[2] + Int(c) - Int('a'))
    '0' <= c <= '9' && starts[3] != 0 && return Char(starts[3] + Int(c) - Int('0'))
    return c
end

is_math_letter(c::Char)::Bool = ('a' <= c <= 'z') || ('A' <= c <= 'Z')
is_small_greek(c::Char)::Bool = 'α' <= c <= 'ω'
