# Single-rounding Float64 engine & multi-target statistical typography.
# Render targets: :latex, :markdown, :html, :typst, :text
#
# The helpers in this file (`fmt_num`, `fmt_int`, `fmt_df`, `fmt_p`, `fmt_ci`, `sym_eq`,
# `unit_math`, `unit_text`, `cell`, `math_wrap`, `en_dash`) form the public toolkit for writing
# custom `render_kind` methods.

const VALID_TARGETS = (:latex, :markdown, :html, :typst, :text)

function _check_target(target::Symbol)
    target in VALID_TARGETS ||
        throw(ArgumentError("Unsupported target :$target. Expected one of $VALID_TARGETS."))
end

"""
    RenderContext(style::AbstractReportStyle, target::Symbol)

Style + output target passed to every [`render_kind`](@ref) method.
Fields: `style`, `cfg` (the resolved [`CustomStyle`](@ref) settings), and `target`.
"""
struct RenderContext
    style::AbstractReportStyle
    cfg::CustomStyle
    target::Symbol
end

function RenderContext(style::AbstractReportStyle, target::Symbol)
    _check_target(target)
    return RenderContext(style, style_config(style), target)
end

"""
    is_math_target(ctx::RenderContext) -> Bool

`true` for `:latex` and `:typst`, where statistics are typeset inside `\$…\$` math.
"""
is_math_target(ctx::RenderContext) = ctx.target === :latex || ctx.target === :typst

# ── Low-level number formatting ─────────────────────────────────────────────────────────

function _insert_thousands(int_str::AbstractString, sep::AbstractString)::String
    n = length(int_str)
    (n <= 3 || isempty(sep)) && return String(int_str)
    buf = IOBuffer()
    first_group = mod(n, 3)
    if first_group > 0
        write(buf, SubString(int_str, 1, first_group))
        write(buf, sep)
    end
    idx = first_group + 1
    while idx <= n
        write(buf, SubString(int_str, idx, idx + 2))
        idx += 3
        idx <= n && write(buf, sep)
    end
    return String(take!(buf))
end

function _thousands_sep(ctx::RenderContext)::String
    ctx.cfg.thousands_sep || return ""
    raw_sep = isnothing(ctx.cfg.thousands_mark) ? (ctx.cfg.decimal_mark == "," ? "." : ",") : ctx.cfg.thousands_mark
    isempty(raw_sep) && return ""
    if ctx.target === :latex
        raw_sep == "," && return "{,}"
        raw_sep == " " && return "\\,"
    end
    return raw_sep
end

function _decimal_sep(ctx::RenderContext)::String
    dm = ctx.cfg.decimal_mark
    return (ctx.target === :latex && dm == ",") ? "{,}" : dm
end

function _minus(ctx::RenderContext)::String
    ctx.target === :html && return "&minus;"
    (ctx.target === :markdown || ctx.target === :text) && return "−"
    return "-"
end

function _pm_op(ctx::RenderContext)::String
    t = ctx.target
    t === :latex && return "\\pm"
    t === :typst && return "plus.minus"
    t === :html && return "&plusmn;"
    return "±"
end

function _nonfinite_token(ctx::RenderContext, x::Real)::String
    if isnan(x)
        ctx.target === :latex && return "\\text{NA}"
        ctx.target === :typst && return "\"NA\""
        return "NA"
    end
    inf = ctx.target === :latex ? "\\infty" : (ctx.target === :typst ? "infinity" : (ctx.target === :html ? "&infin;" : "∞"))
    return x < 0 ? _minus(ctx) * inf : inf
end

# Round once from Float64 directly to the requested number of decimals (no `-0.00`).
function _format_float(
    x::Float64,
    digits::Int;
    leading_zero::Bool = true,
    signed::Bool = false,
    thousands_sep::AbstractString = "",
    decimal_sep::AbstractString = ".",
    minus::AbstractString = "-",
)::String
    digits = max(0, digits)
    raw = Printf.format(Printf.Format("%.$(digits)f"), abs(x))
    is_zero = all(c -> c == '0' || c == '.', raw)
    is_neg = x < 0 && !is_zero

    dot_idx = findfirst(==('.'), raw)
    int_part = isnothing(dot_idx) ? raw : raw[1:(dot_idx - 1)]
    frac_part = isnothing(dot_idx) ? "" : raw[(dot_idx + 1):end]
    if !isempty(thousands_sep)
        int_part = _insert_thousands(int_part, thousands_sep)
    end
    if !leading_zero && int_part == "0" && !isempty(frac_part)
        int_part = ""
    end
    body = isempty(frac_part) ? int_part : "$(int_part)$(decimal_sep)$(frac_part)"
    prefix = is_neg ? minus : (signed && x > 0 && !is_zero ? "+" : "")
    return prefix * body
end

"""
    fmt_num(ctx, x; digits, bounded = false, signed = false, thousands = true) -> String

Single-round `x` to `digits` decimals as a bare number token for `ctx.target`.
`bounded = true` applies the style's leading-zero rule; `signed = true` prepends `+` to positives.
Non-finite values render as `NA` / `∞`.
"""
function fmt_num(
    ctx::RenderContext,
    x::Real;
    digits::Integer,
    bounded::Bool = false,
    signed::Bool = false,
    thousands::Bool = true,
)::String
    xf = Float64(x)
    isfinite(xf) || return _nonfinite_token(ctx, xf)
    return _format_float(
        xf,
        Int(digits);
        leading_zero = bounded ? ctx.cfg.leading_zero_bounded : true,
        signed = signed || ctx.cfg.plus_sign,
        thousands_sep = (thousands && !bounded) ? _thousands_sep(ctx) : "",
        decimal_sep = _decimal_sep(ctx),
        minus = _minus(ctx),
    )
end

"""
    fmt_int(ctx, n) -> String

Format an integer count with the style's thousands separator.
"""
function fmt_int(ctx::RenderContext, n::Real)::String
    nf = Float64(n)
    isfinite(nf) || return _nonfinite_token(ctx, nf)
    ni = round(Int, nf)
    s = _insert_thousands(string(abs(ni)), _thousands_sep(ctx))
    return ni < 0 ? _minus(ctx) * s : s
end

"""
    fmt_df(ctx, df) -> String

Degrees of freedom: integers without decimals, corrected (non-integer) `df` with `df_digits` decimals.
"""
function fmt_df(ctx::RenderContext, df::Real)::String
    dff = Float64(df)
    isfinite(dff) || return _nonfinite_token(ctx, dff)
    abs(dff - round(dff)) < 1e-9 && return fmt_int(ctx, dff)
    return fmt_num(ctx, dff; digits = ctx.cfg.df_digits)
end

"""
    en_dash(ctx) -> String

Target-appropriate en dash for ranges (`--` in LaTeX).
"""
en_dash(ctx::RenderContext) = ctx.target === :latex ? "--" : (ctx.target === :html ? "&ndash;" : "–")

"""
    math_wrap(ctx, s) -> String

Wrap `s` in `\$…\$` for math targets (`:latex`, `:typst`); return `s` unchanged otherwise.
"""
math_wrap(ctx::RenderContext, s::AbstractString) = is_math_target(ctx) ? "\$$(s)\$" : String(s)

"""
    cell(ctx, s) -> String

Make a bare number token safe for prose or table cells: on math targets, tokens containing
anything other than digits, dots, and thousands separators (signs, `\\infty`, `NA`) are wrapped in `\$…\$`.
"""
function cell(ctx::RenderContext, s::AbstractString)::String
    is_math_target(ctx) || return String(s)
    return occursin(r"^[0-9.,{}]+$", s) ? String(s) : "\$$(s)\$"
end

# ── Units ───────────────────────────────────────────────────────────────────────────────

function _parse_micro_unit(u::AbstractString)::Union{String,Nothing}
    if startswith(u, "μ") || startswith(u, "µ")
        rest = u[nextind(u, firstindex(u)):end]
        return isempty(rest) ? nothing : String(rest)
    elseif length(u) >= 2 && startswith(u, "u") && isuppercase(u[2])
        # ASCII shorthand for micro-prefixed uppercase SI units ("uV", "uM", "uA", "uL")
        return String(u[2:end])
    end
    return nothing
end

"""
    unit_math(ctx, unit) -> String

Unit suffix to append *inside* math (`:latex`/`:typst`), e.g. `\\,\\mu\\text{V}`; plain suffix otherwise.
"""
function unit_math(ctx::RenderContext, unit::AbstractString)::String
    isempty(unit) && return ""
    is_math_target(ctx) || return unit_text(ctx, unit)
    u = String(unit)
    micro = _parse_micro_unit(u)
    if ctx.target === :latex
        u == "%" && return "\\%"
        if !isnothing(micro)
            mu = ctx.cfg.micro_symbol === :upgreek ? "\\upmu" : "\\mu"
            return "\\,$(mu)\\text{$(micro)}"
        end
        return "\\,\\text{$(u)}"
    else # :typst
        u == "%" && return "\"%\""
        return " thin \"$(isnothing(micro) ? u : "μ" * micro)\""
    end
end

"""
    unit_text(ctx, unit) -> String

Unit suffix to append to text *outside* math, e.g. `~ms` or `\$\\,\\mu\\text{V}\$` in LaTeX.
"""
function unit_text(ctx::RenderContext, unit::AbstractString)::String
    isempty(unit) && return ""
    u = String(unit)
    micro = _parse_micro_unit(u)
    t = ctx.target
    if u == "%"
        return t === :latex ? "\\%" : "%"
    elseif t === :latex
        if !isnothing(micro)
            mu = ctx.cfg.micro_symbol === :upgreek ? "\\upmu" : "\\mu"
            return "\$\\,$(mu)\\text{$(micro)}\$"
        end
        return "~$(u)"
    elseif t === :html
        return "&nbsp;" * (isnothing(micro) ? u : "&mu;" * micro)
    else
        return " " * (isnothing(micro) ? u : "μ" * micro)
    end
end

# ── Symbol equations, p-values, confidence intervals ───────────────────────────────────

"""
    sym_eq(ctx, sym::Symbol, value::AbstractString; unit = "", lhs = nothing) -> String

Render `sym = value[unit]` for `ctx.target` using the symbol table (see [`register_symbol!`](@ref)),
e.g. `\$\\eta_{p}^{2} = .543\$` (LaTeX) or `*M* = 1.94 μV` (Markdown). Pass `lhs` to override the
left-hand side markup (e.g. `t(46)`).
"""
function sym_eq(
    ctx::RenderContext,
    sym::Symbol,
    value::AbstractString;
    unit::AbstractString = "",
    lhs::Union{AbstractString,Nothing} = nothing,
)::String
    l = isnothing(lhs) ? symbol_markup(sym, ctx.target) : lhs
    if is_math_target(ctx)
        return "\$$(l) = $(value)$(unit_math(ctx, unit))\$"
    else
        return "$(l) = $(value)$(unit_text(ctx, unit))"
    end
end

"""
    sym_with_df(ctx, sym::Symbol, df) -> String

Left-hand side with degrees of freedom, e.g. `t(46)`, `F(1, 46)`, `\\chi^{2}(2, N = 47)`.
`df` may be a number, a tuple/vector of numbers, or a pre-formatted string.
"""
function sym_with_df(ctx::RenderContext, sym::Symbol, df)::String
    df_s = if df isa AbstractString
        df
    elseif df isa Union{Tuple,AbstractVector}
        join((d isa AbstractString ? d : fmt_df(ctx, d) for d in df), ", ")
    else
        fmt_df(ctx, df)
    end
    return "$(symbol_markup(sym, ctx.target))($(df_s))"
end

function _format_scientific(ctx::RenderContext, x::Float64, digits::Int)::String
    exp10 = floor(Int, log10(abs(x)))
    mant = abs(x) / (10.0^exp10)
    if round(mant; digits = digits) >= 10.0
        mant /= 10.0
        exp10 += 1
    end
    m_str = _format_float(mant, digits; decimal_sep = _decimal_sep(ctx))
    t = ctx.target
    t === :latex && return "$(m_str) \\times 10^{$(exp10)}"
    t === :typst && return "$(m_str) times 10^($(exp10))"
    t === :html && return "$(m_str) &times; 10<sup>$(exp10)</sup>"
    t === :markdown && return "\$$(m_str) \\times 10^{$(exp10)}\$"
    return "$(m_str)e$(exp10)"
end

_format_scientific_p(ctx::RenderContext, p::Float64, digits::Int) = _format_scientific(ctx, p, digits)

"""
    fmt_bf(ctx::RenderContext, bf::Real; digits = ctx.cfg.es_digits, label = :bf01)
        -> NamedTuple{(:op, :val, :cell, :clause)}

Format a Bayes factor under the style's rules, applying scientific notation (when `bf_exact = true`)
or threshold clamping (`> bf_scientific_above` / `< bf_scientific_below` when `bf_exact = false`)
for extreme values.
"""
function fmt_bf(ctx::RenderContext, bf::Real; digits::Integer = ctx.cfg.es_digits, label::Symbol = :bf01)
    cfg = ctx.cfg
    bff = Float64(bf)
    op, val = if !isfinite(bff)
        ("=", _nonfinite_token(ctx, bff))
    elseif bff <= 0.0
        ("=", fmt_num(ctx, bff; digits = digits))
    elseif cfg.bf_exact
        if bff >= cfg.bf_scientific_above || bff < cfg.bf_scientific_below
            ("=", _format_scientific(ctx, bff, cfg.bf_scientific_digits))
        else
            ("=", fmt_num(ctx, bff; digits = digits))
        end
    else
        if bff > cfg.bf_scientific_above
            (">", fmt_num(ctx, cfg.bf_scientific_above; digits = 0))
        elseif bff < cfg.bf_scientific_below
            d_lo = max(Int(digits), ceil(Int, -log10(cfg.bf_scientific_below)))
            ("<", fmt_num(ctx, cfg.bf_scientific_below; digits = d_lo))
        else
            ("=", fmt_num(ctx, bff; digits = digits))
        end
    end
    t = ctx.target
    op_out = t === :html ? (op == "<" ? "&lt;" : (op == ">" ? "&gt;" : "=")) : op
    sym = symbol_markup(label, t)
    rel = is_math_target(ctx) ? "\$$(op) $(val)\$" : "$(op_out) $(val)"
    cell_s = op == "=" ? cell(ctx, val) : rel
    clause = is_math_target(ctx) ? "\$$(sym) $(op) $(val)\$" : "$(sym) $(op_out) $(val)"
    return (op = op, val = val, cell = cell_s, clause = clause)
end

"""
    fmt_p(ctx, p; label = :p) -> NamedTuple{(:op, :val, :cell, :rel, :clause)}

Single-round a raw `p`-value under the style's rules:
- `op`: `"="`, `"<"`, or `">"`
- `val`: bare token (`".012"`, `".001"`)
- `cell`: table-cell form (`".012"`, `"\$< .001\$"` in LaTeX)
- `rel`: relation plus value, always including the operator (`"\$= .012\$"`, `"\$< .001\$"`)
- `clause`: full clause (`"\$p = .012\$"`, `"*p* < .001"`)

`label` sets the symbol used in `clause` (e.g. `:p_min`, `:p_adj`, `:p_fwer`). The style's
`p_uppercase` setting only applies to the plain `:p` label.
"""
function fmt_p(ctx::RenderContext, p::Real; label::Symbol = :p)
    cfg = ctx.cfg
    pf = Float64(p)
    op, val = if !isfinite(pf)
        ("=", _nonfinite_token(ctx, pf))
    else
        pf = clamp(pf, 0.0, 1.0)
        sci_cutoff = max(cfg.p_scientific_below, 0.5 * 10.0^(-cfg.p_digits))
        if cfg.p_exact && pf < sci_cutoff
            pf <= 0.0 ? ("<", _format_scientific_p(ctx, floatmin(Float64), cfg.p_scientific_digits)) :
            ("=", _format_scientific_p(ctx, pf, cfg.p_scientific_digits))
        elseif !cfg.p_exact && pf < cfg.p_min
            ("<", fmt_num(ctx, cfg.p_min; digits = cfg.p_digits, bounded = true))
        elseif pf < 1.0 && pf >= 1.0 - 0.5 * 10.0^(-cfg.p_digits)
            (">", fmt_num(ctx, 1.0 - 10.0^(-cfg.p_digits); digits = cfg.p_digits, bounded = true))
        else
            ("=", fmt_num(ctx, pf; digits = cfg.p_digits, bounded = true))
        end
    end

    t = ctx.target
    op_out = t === :html ? (op == "<" ? "&lt;" : (op == ">" ? "&gt;" : "=")) : op
    p_sym = symbol_markup(label === :p ? (cfg.p_uppercase ? :P : :p) : label, t)

    rel = is_math_target(ctx) ? "\$$(op) $(val)\$" : "$(op_out) $(val)"
    cell_s = op == "=" ? cell(ctx, val) : rel
    clause = is_math_target(ctx) ? "\$$(p_sym) $(op) $(val)\$" : "$(p_sym) $(op_out) $(val)"
    return (op = op, val = val, cell = cell_s, rel = rel, clause = clause)
end

function _ci_sep_math(ctx::RenderContext)::String
    sep = ctx.cfg.ci_sep
    any(isletter, sep) || return sep
    ctx.target === :latex && return "\\text{$(sep)}"
    ctx.target === :typst && return " \"$(sep)\" "
    return sep
end

"""
    fmt_ci(ctx, low, high; digits, bounded = false, signed = false, unit = "",
           prefix = true, level = ctx.cfg.ci_level) -> String

Render a confidence interval, e.g. `95\\% CI \$[1.99, 4.81]\$` (LaTeX) or `95% CI [1.99, 4.81]`.
With `prefix = false` (or `ci_prefix = false` in the style) only the bracketed interval is returned.
Unit placement follows `ctx.cfg.ci_unit_position` (`:inside`, `:outside`, or `:both`).
"""
function fmt_ci(
    ctx::RenderContext,
    low::Real,
    high::Real;
    digits::Integer,
    bounded::Bool = false,
    signed::Bool = false,
    unit::AbstractString = "",
    prefix::Bool = true,
    level::Real = ctx.cfg.ci_level,
)::String
    cfg = ctx.cfg
    lo_s = fmt_num(ctx, low; digits = digits, bounded = bounded, signed = signed)
    hi_s = fmt_num(ctx, high; digits = digits, bounded = bounded, signed = signed)
    bL, bR = cfg.ci_brackets
    pos = cfg.ci_unit_position
    pos in (:inside, :outside, :both) ||
        throw(ArgumentError("`ci_unit_position` must be :inside, :outside, or :both, got :$pos"))

    bracket = if is_math_target(ctx)
        um = unit_math(ctx, unit)
        sep = _ci_sep_math(ctx)
        if pos === :outside
            "\$$(bL)$(lo_s)$(sep)$(hi_s)$(bR)$(um)\$"
        elseif pos === :both
            "\$$(bL)$(lo_s)$(um)$(sep)$(hi_s)$(um)$(bR)\$"
        else
            "\$$(bL)$(lo_s)$(sep)$(hi_s)$(um)$(bR)\$"
        end
    else
        ut = unit_text(ctx, unit)
        if pos === :outside
            "$(bL)$(lo_s)$(cfg.ci_sep)$(hi_s)$(bR)$(ut)"
        elseif pos === :both
            "$(bL)$(lo_s)$(ut)$(cfg.ci_sep)$(hi_s)$(ut)$(bR)"
        else
            "$(bL)$(lo_s)$(cfg.ci_sep)$(hi_s)$(ut)$(bR)"
        end
    end
    (prefix && cfg.ci_prefix) || return bracket
    pct = round(Int, 100 * Float64(level))
    lbl = cfg.ci_label
    pct_tok = ctx.target === :latex ? "$(pct)\\%" : "$(pct)%"
    lbl_s = isempty(lbl) ? "" : (startswith(lbl, "-") ? lbl : " " * lbl)
    return "$(pct_tok)$(lbl_s) " * bracket
end

"""
    format_num(x::Real, style::AbstractReportStyle; kwargs...) -> String
    format_num(x::Real; style = APA7(), target::Symbol = :text,
               digits = nothing, bounded::Bool = false, signed::Bool = false,
               thousands::Bool = true, unit::AbstractString = "") -> String

Store-free number formatter using `style` and `target`.
"""
function format_num(
    x::Real,
    style::AbstractReportStyle;
    target::Symbol = :text,
    digits::Union{Integer,Nothing} = nothing,
    bounded::Bool = false,
    signed::Bool = false,
    thousands::Bool = true,
    unit::AbstractString = "",
)::String
    ctx = RenderContext(style, target)
    dig = isnothing(digits) ? ctx.cfg.stat_digits : Int(digits)
    s = fmt_num(ctx, x; digits = dig, bounded = bounded, signed = signed, thousands = thousands)
    isempty(unit) && return cell(ctx, s)
    if is_math_target(ctx)
        if unit == "%" && cell(ctx, s) == s
            return s * unit_text(ctx, unit)
        end
        return math_wrap(ctx, s * unit_math(ctx, unit))
    end
    return s * unit_text(ctx, unit)
end

format_num(x::Real; style::AbstractReportStyle = APA7(), kwargs...) = format_num(x, style; kwargs...)

"""
    format_ci(low::Real, high::Real, style::AbstractReportStyle; kwargs...) -> String
    format_ci(low::Real, high::Real; style = APA7(), target::Symbol = :text,
              digits = nothing, bounded::Bool = false, signed::Bool = false,
              unit::AbstractString = "", prefix::Bool = true, level = nothing) -> String

Store-free confidence-interval formatter using `style` and `target`.
"""
function format_ci(
    low::Real,
    high::Real,
    style::AbstractReportStyle;
    target::Symbol = :text,
    digits::Union{Integer,Nothing} = nothing,
    bounded::Bool = false,
    signed::Bool = false,
    unit::AbstractString = "",
    prefix::Bool = true,
    level::Union{Real,Nothing} = nothing,
)::String
    ctx = RenderContext(style, target)
    dig = isnothing(digits) ? ctx.cfg.stat_digits : Int(digits)
    lvl = isnothing(level) ? ctx.cfg.ci_level : Float64(level)
    return fmt_ci(ctx, low, high; digits = dig, bounded = bounded, signed = signed, unit = unit, prefix = prefix, level = lvl)
end

format_ci(low::Real, high::Real; style::AbstractReportStyle = APA7(), kwargs...) = format_ci(low, high, style; kwargs...)

"""
    fmt_stars(ctx::RenderContext, p::Real; superscript::Bool = false) -> String

Format significance stars for a `p`-value according to `ctx.cfg.sig_thresholds`
(default: `< .001` → `"***"`, `< .01` → `"**"`, `< .05` → `"*"`, otherwise `ctx.cfg.sig_ns`).
With `superscript = false` (default), returns target-escaped plain stars suitable for a dedicated
significance column; with `superscript = true`, formats stars as superscripts for attaching
directly to numeric cells (e.g. `\$^{*}\$`, `#super[\\*]`, `^\\*^`, `<sup>*</sup>`).
"""
function fmt_stars(ctx::RenderContext, p::Real; superscript::Bool = false)::String
    pf = Float64(p)
    isfinite(pf) || return ""
    pf = clamp(pf, 0.0, 1.0)
    sym = ctx.cfg.sig_ns
    for (thr, label) in sort(ctx.cfg.sig_thresholds; by = first)
        if pf < thr
            sym = label
            break
        end
    end
    isempty(sym) && return ""
    t = ctx.target
    if !superscript
        return escape_text(ctx, sym)
    end
    if t === :latex
        if all(c -> c == '*' || c == '†' || c == '‡', sym)
            inner = replace(sym, "†" => "\\dagger", "‡" => "\\ddagger")
            return "\$^{$(inner)}\$"
        end
        return "\\textsuperscript{$(escape_text(ctx, sym))}"
    elseif t === :typst
        return "#super[$(escape_text(ctx, sym))]"
    elseif t === :markdown
        return "^$(escape_text(ctx, sym))^"
    elseif t === :html
        return "<sup>$(escape_text(ctx, sym))</sup>"
    else
        return sym
    end
end

"""
    format_p(p::Real, style::AbstractReportStyle = APA7(); target::Symbol = :text, bare::Bool = false,
             label::Symbol = :p, stars::Union{Bool,Symbol} = false) -> String

Format a single `p`-value (clause such as `p = .012`, or the table-cell form when `bare = true`).
`label` changes the symbol, e.g. `format_p(0.0004; label = :p_min)` gives `p_min < .001`.
Pass `stars = true` to append superscript significance stars, or `stars = :only` to return only
the plain significance stars (`"***"`, `"**"`, `"*"`, or `sig_ns`).
"""
function format_p(
    p::Real,
    style::AbstractReportStyle = APA7();
    target::Symbol = :text,
    bare::Bool = false,
    label::Symbol = :p,
    stars::Union{Bool,Symbol} = false,
)::String
    ctx = RenderContext(style, target)
    stars === :only && return fmt_stars(ctx, p; superscript = false)
    parts = fmt_p(ctx, p; label = label)
    base = bare ? parts.cell : parts.clause
    if stars === true || stars === :attach
        return base * fmt_stars(ctx, p; superscript = true)
    elseif stars === false
        return base
    else
        throw(ArgumentError("Unsupported `stars` option $(repr(stars)). Expected `false`, `true`, `:attach`, or `:only`."))
    end
end

# ── Plain-text escaping & Unicode typography across targets ─────────────────────────────

const _LATEX_UNICODE_MAP = Dict{Char,String}(
    '\\' => "\\textbackslash{}",
    '{' => "\\{",
    '}' => "\\}",
    '$' => "\\\$",
    '%' => "\\%",
    '&' => "\\&",
    '#' => "\\#",
    '_' => "\\_",
    '^' => "\\textasciicircum{}",
    '~' => "\\textasciitilde{}",
    '<' => "\$<\$",
    '>' => "\$>\$",
    '\u00a0' => "~",
    '×' => "\$\\times\$",
    '±' => "\$\\pm\$",
    '−' => "\$-\$" ,
    '–' => "--",
    '—' => "---",
    '≤' => "\$\\leq\$",
    '≥' => "\$\\geq\$",
    '≠' => "\$\\neq\$",
    '≈' => "\$\\approx\$",
    '∞' => "\$\\infty\$",
    '·' => "\$\\cdot\$",
    '°' => "\$^{\\circ}\$",
    '′' => "\$'\$",
    '†' => "\\textdagger{}",
    '‡' => "\\textdaggerdbl{}",
    '²' => "\$^{2}\$",
    '³' => "\$^{3}\$",
    'α' => "\$\\alpha\$",
    'β' => "\$\\beta\$",
    'γ' => "\$\\gamma\$",
    'δ' => "\$\\delta\$",
    'ε' => "\$\\varepsilon\$",
    'η' => "\$\\eta\$",
    'θ' => "\$\\theta\$",
    'λ' => "\$\\lambda\$",
    'ρ' => "\$\\rho\$",
    'σ' => "\$\\sigma\$",
    'τ' => "\$\\tau\$",
    'χ' => "\$\\chi\$",
    'ω' => "\$\\omega\$",
    'Δ' => "\$\\Delta\$",
    'Σ' => "\$\\Sigma\$",
    'Ω' => "\$\\Omega\$",
)

function _escape_latex(ctx::RenderContext, s::AbstractString)::String
    buf = IOBuffer()
    for c in s
        if c == 'μ' || c == 'µ'
            write(buf, ctx.cfg.micro_symbol === :upgreek ? "\$\\upmu\$" : "\$\\mu\$")
        else
            rep = get(_LATEX_UNICODE_MAP, c, nothing)
            isnothing(rep) ? write(buf, c) : write(buf, rep)
        end
    end
    return String(take!(buf))
end

const _TYPST_ESCAPE_CHARS = Set{Char}(('\\', '#', '$', '*', '_', '<', '>', '@', '[', ']', '~', '`'))

function _escape_typst(s::AbstractString)::String
    buf = IOBuffer()
    i = firstindex(s)
    last_i = lastindex(s)
    while i <= last_i
        c = s[i]
        nxt = i < last_i ? s[nextind(s, i)] : '\0'
        if c in _TYPST_ESCAPE_CHARS || (c == '/' && (nxt == '/' || nxt == '*'))
            write(buf, '\\', c)
        else
            write(buf, c)
        end
        i = nextind(s, i)
    end
    return String(take!(buf))
end

const _MARKDOWN_ESCAPE_CHARS = Set{Char}(('\\', '*', '_', '`', '$', '|', '<', '>'))

function _escape_markdown(s::AbstractString)::String
    buf = IOBuffer()
    for c in s
        if c in _MARKDOWN_ESCAPE_CHARS
            write(buf, '\\', c)
        else
            write(buf, c)
        end
    end
    return String(take!(buf))
end

function _escape_html(s::AbstractString)::String
    buf = IOBuffer()
    for c in s
        if c == '&'
            write(buf, "&amp;")
        elseif c == '<'
            write(buf, "&lt;")
        elseif c == '>'
            write(buf, "&gt;")
        else
            write(buf, c)
        end
    end
    return String(take!(buf))
end

"""
    escape_text(ctx::RenderContext, s::AbstractString) -> String

Escape plain Unicode prose (such as `"Condition × Dose"`, `"Accuracy (%)"`, or `"Amplitude (μV)"`)
so it renders safely on `ctx.target` without requiring backend-specific markup.
"""
function escape_text(ctx::RenderContext, s::AbstractString)::String
    t = ctx.target
    t === :latex && return _escape_latex(ctx, s)
    t === :typst && return _escape_typst(s)
    t === :markdown && return _escape_markdown(s)
    t === :html && return _escape_html(s)
    return String(s)
end
