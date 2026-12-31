# Publication table construction and rendering (LaTeX booktabs/threeparttable/longtable, Markdown/Quarto, Typst)

const _VALID_ALIGN = (:l, :c, :r, :S)

function _norm_font_size(fs)::Union{String,Nothing}
    isnothing(fs) && return nothing
    s = lstrip(strip(String(fs)), '\\')
    return isempty(s) ? nothing : s
end

function _build_latex_options(
    latex_options::Union{LatexTableOptions,Nothing},
    floating::Bool,
    only_contents::Bool,
    environment::Symbol,
    two_column::Bool,
    landscape::Bool,
    placement::AbstractString,
    font_size::Union{AbstractString,Nothing},
)::LatexTableOptions
    isnothing(latex_options) || return _validate_latex_options(latex_options)
    return _validate_latex_options(LatexTableOptions(
        floating = floating,
        only_contents = only_contents,
        environment = environment,
        two_column = two_column,
        landscape = landscape,
        placement = String(placement),
        font_size = _norm_font_size(font_size),
    ))
end

# ── Structured dynamic-rounding cell constructors ───────────────────────────────────────

function _num_cell(
    v::Real;
    digits::Union{Int,Nothing} = nothing,
    digits_kind::Union{String,Nothing} = nothing,
    signed::Bool = false,
    is_p::Bool = false,
    bounded::Bool = false,
    is_df::Bool = false,
    is_int::Bool = false,
    is_pct::Bool = false,
    is_stars::Bool = false,
    attach_stars::Bool = false,
    p_val::Union{Real,Nothing} = nothing,
)
    d = OrderedDict{String,Any}("__num__" => Float64(v))
    isnothing(digits) || (d["digits"] = Int(digits))
    isnothing(digits_kind) || (d["digits_kind"] = digits_kind)
    signed && (d["signed"] = true)
    is_p && (d["is_p"] = true)
    bounded && (d["bounded"] = true)
    is_df && (d["is_df"] = true)
    is_int && (d["is_int"] = true)
    is_pct && (d["is_pct"] = true)
    is_stars && (d["is_stars"] = true)
    attach_stars && (d["attach_stars"] = true)
    isnothing(p_val) || (d["p_val"] = Float64(p_val))
    return d
end

_df_pair_cell(df1::Real, df2::Real) = OrderedDict{String,Any}("__df_pair__" => Any[Float64(df1), Float64(df2)])

function _ci_cell(
    lo::Real,
    hi::Real;
    digits::Union{Int,Nothing} = nothing,
    digits_kind::Union{String,Nothing} = nothing,
    signed::Bool = false,
    bounded::Bool = false,
    unit::AbstractString = "",
    prefix::Bool = false,
)
    d = OrderedDict{String,Any}("__ci__" => Any[Float64(lo), Float64(hi)], "prefix" => prefix)
    isnothing(digits) || (d["digits"] = Int(digits))
    isnothing(digits_kind) || (d["digits_kind"] = digits_kind)
    signed && (d["signed"] = true)
    bounded && (d["bounded"] = true)
    isempty(unit) || (d["unit"] = String(unit))
    return d
end

function _stat_pair_cell(
    a::Real,
    b::Real;
    digits::Union{Int,Nothing} = nothing,
    digits_kind::Union{String,Nothing} = "desc",
    signed::Bool = false,
    p_val::Union{Real,Nothing} = nothing,
    attach_stars::Bool = false,
)
    d = OrderedDict{String,Any}("__stat_pair__" => Any[Float64(a), Float64(b)])
    isnothing(digits) || (d["digits"] = Int(digits))
    isnothing(digits_kind) || (d["digits_kind"] = digits_kind)
    signed && (d["signed"] = true)
    attach_stars && (d["attach_stars"] = true)
    isnothing(p_val) || (d["p_val"] = Float64(p_val))
    return d
end

function _m_ci_cell(
    m::Real,
    lo::Real,
    hi::Real;
    digits::Union{Int,Nothing} = nothing,
    digits_kind::Union{String,Nothing} = "desc",
    signed::Bool = false,
)
    d = OrderedDict{String,Any}("__m_ci__" => Any[Float64(m), Float64(lo), Float64(hi)])
    isnothing(digits) || (d["digits"] = Int(digits))
    isnothing(digits_kind) || (d["digits_kind"] = digits_kind)
    signed && (d["signed"] = true)
    return d
end

function _pm_cell(
    m::Real,
    s::Real;
    digits::Union{Int,Nothing} = nothing,
    digits_kind::Union{String,Nothing} = "desc",
    signed::Bool = false,
)
    d = OrderedDict{String,Any}("__pm__" => Any[Float64(m), Float64(s)])
    isnothing(digits) || (d["digits"] = Int(digits))
    isnothing(digits_kind) || (d["digits_kind"] = digits_kind)
    signed && (d["signed"] = true)
    return d
end

_ref_stars_cell(val_key::AbstractString, entry_key::AbstractString) =
    OrderedDict{String,Any}("__ref_stars__" => Any[String(val_key), String(entry_key)])

function _ci_header_label(style::AbstractReportStyle; level::Real = style_config(style).ci_level, prefix::AbstractString = "")::String
    cfg = style_config(style)
    pct = round(Int, 100 * Float64(level))
    lbl = cfg.ci_label
    lbl_s = isempty(lbl) ? "" : (startswith(lbl, "-") ? lbl : " " * lbl)
    core = "$(pct)%$(lbl_s)"
    return isempty(prefix) ? core : "$(prefix) $(core)"
end

function _norm_spanners(spanners, ncols::Int)::Vector{Pair{TableText,UnitRange{Int}}}
    isnothing(spanners) && return Pair{TableText,UnitRange{Int}}[]
    out = Pair{TableText,UnitRange{Int}}[]
    used = falses(ncols)
    for sp in spanners
        lbl, rng_raw = sp isa Pair ? (first(sp), last(sp)) : (sp[1], sp[2])
        rng = if rng_raw isa UnitRange
            Int(first(rng_raw)):Int(last(rng_raw))
        elseif rng_raw isa Integer
            Int(rng_raw):Int(rng_raw)
        else
            Int(rng_raw[1]):Int(rng_raw[2])
        end
        (1 <= first(rng) && last(rng) <= ncols && first(rng) <= last(rng)) ||
            throw(ArgumentError("Spanner range $(rng) out of bounds for table with $ncols columns"))
        for c in rng
            used[c] && throw(ArgumentError("Overlapping spanners at column $c"))
            used[c] = true
        end
        push!(out, _norm_text(lbl) => rng)
    end
    sort!(out; by = p -> first(last(p)))
    return out
end

# ── Star legend / automatic note helpers ────────────────────────────────────────────────

function _fmt_threshold(thr::Float64, cfg::CustomStyle)::String
    s = rstrip(Printf.format(Printf.Format("%.6f"), thr), '0')
    dot = findfirst(==('.'), s)
    if isnothing(dot)
        s = s * ".00"
    elseif length(s) - dot < 2
        s = s * repeat('0', 2 - (length(s) - dot))
    end
    s = (!cfg.leading_zero_bounded && startswith(s, "0.")) ? s[2:end] : s
    return cfg.decimal_mark == "." ? s : replace(s, "." => cfg.decimal_mark)
end

function _stars_note_parts(style::AbstractReportStyle = APA7())::Vector{Any}
    cfg = style_config(style)
    thrs = sort(cfg.sig_thresholds; by = first, rev = true)
    isempty(thrs) && return Any[]
    parts = Any[]
    for (i, (thr, sym)) in enumerate(thrs)
        i > 1 && push!(parts, ", ")
        push!(parts, sym)
        push!(parts, :p)
        push!(parts, " < " * _fmt_threshold(thr, cfg))
    end
    push!(parts, ".")
    return parts
end

function _join_note_sentences(sentences::Vector{Vector{Any}})::TableText
    nonempty = filter(!isempty, sentences)
    isempty(nonempty) && return ""
    parts = Any[]
    for (i, s) in enumerate(nonempty)
        i > 1 && push!(parts, " ")
        append!(parts, s)
    end
    return RichText(parts)
end

function _check_stars_mode(include_stars)::Symbol
    include_stars === false && return :none
    (include_stars === true || include_stars === :attach) && return :attach
    include_stars === :column && return :column
    throw(ArgumentError("Unsupported star mode $(repr(include_stars)). Expected `false`, `true`, `:attach`, or `:column`."))
end

"""
    ReportTable(headers, rows; subheaders = nothing, align = nothing,
                indent_rows = nothing, caption = "", label = "", note = "",
                note_macro = :tablenotes, floating = true, only_contents = false,
                environment = :tabular, two_column = false, landscape = false,
                placement = "htbp", font_size = "footnotesize", source = nothing)
    ReportTable(name, headers, rows; kwargs...)
    ReportTable(table_source; headers = nothing, columns = nothing, digits = 2,
                signed_cols = Set(), p_cols = Set(), bounded_cols = Set(),
                star_cols = Set(), p_stars = false, kwargs...)
    ReportTable(name, table_source; kwargs...)
    ReportTable(models::AbstractVector{<:Pair{<:AbstractString}}; kwargs...)

Construct a formatted statistical table from explicit rows (supporting [`ReportRef`](@ref)
cells, `nothing`/`missing` em-dash placeholders, and [`TableGroupRow`](@ref) section headers),
from any `Tables.jl`-compatible table (e.g. `DataFrame`, `Vector{<:NamedTuple}`), or directly from
statistical results (`AnovaResult`, `EmmeansResult`, `PairwiseResult`, `GLM`, `MixedModel`, or
`["Model 1" => m1, "Model 2" => m2]` pairs).

Column alignments accept `:l`, `:c`, `:r`, and `:S` (`siunitx` decimal alignment in LaTeX;
falls back to right-alignment in Markdown and Typst).
"""
ReportTable(headers::AbstractVector, rows::AbstractVector; kwargs...) = ReportTable("", headers, rows; kwargs...)

_norm_cell(c) = c isa Pair{Symbol} ? Sym(c.first, c.second) : (c isa Tuple ? RichText(Any[c...]) : c)

function ReportTable(
    name::AbstractString,
    headers::AbstractVector,
    rows::AbstractVector;
    subheaders::Union{AbstractVector,Nothing} = nothing,
    spanners = nothing,
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    indent_rows::Union{AbstractVector{Bool},Nothing} = nothing,
    caption = "",
    label::AbstractString = "",
    note = "",
    note_macro::Symbol = :tablenotes,
    floating::Bool = true,
    only_contents::Bool = false,
    environment::Symbol = :tabular,
    two_column::Bool = false,
    landscape::Bool = false,
    placement::AbstractString = "htbp",
    font_size::Union{AbstractString,Nothing} = "footnotesize",
    latex_options::Union{LatexTableOptions,Nothing} = nothing,
    source::Union{AbstractString,Nothing} = nothing,
)
    ncols = length(headers)
    ncols >= 1 || throw(ArgumentError("ReportTable requires at least 1 column"))
    if !isnothing(subheaders)
        length(subheaders) == ncols || throw(ArgumentError("subheaders length must match headers ($ncols)"))
    end
    al = isnothing(align) ? vcat([:l], fill(:r, ncols - 1)) : collect(align)
    length(al) == ncols || throw(ArgumentError("align length must match headers ($ncols)"))
    for a in al
        a in _VALID_ALIGN || throw(ArgumentError("Unsupported column alignment :$a. Expected one of $_VALID_ALIGN."))
    end

    clean_rows = Any[]
    for r in rows
        if r isa TableGroupRow
            push!(clean_rows, r)
        else
            rc = Any[_norm_cell(c) for c in r]
            length(rc) == ncols || throw(ArgumentError("Row length $(length(rc)) does not match headers ($ncols)"))
            push!(clean_rows, rc)
        end
    end

    ind = isnothing(indent_rows) ? fill(false, length(clean_rows)) : collect(Bool, indent_rows)
    length(ind) == length(clean_rows) || throw(ArgumentError("indent_rows length must match rows"))

    lopts = _build_latex_options(latex_options, floating, only_contents, environment, two_column, landscape, placement, font_size)
    spans = _norm_spanners(spanners, ncols)

    return ReportTable(
        String(name),
        TableText[_norm_text(h) for h in headers],
        isnothing(subheaders) ? nothing : TableText[_norm_text(h) for h in subheaders],
        al,
        clean_rows,
        ind,
        _norm_text(caption),
        String(label),
        _norm_text(note),
        note_macro,
        isnothing(source) ? nothing : String(source),
        lopts,
        spans,
    )
end

ReportTable(tbl; kwargs...) = ReportTable("", tbl; kwargs...)

function _parse_combine_rules(combine_cols, cols::Vector{Symbol}, style::AbstractReportStyle)
    rules = Dict{Symbol,NamedTuple{(:cols, :mode, :header),Tuple{Vector{Symbol},Symbol,TableText}}}()
    absorbed = Set{Symbol}()
    isempty(combine_cols) && return (rules, absorbed)
    col_set = Set{Symbol}(cols)
    for item in combine_cols
        src_raw, spec = item isa Pair ? (first(item), last(item)) : (item[1], item[2])
        src = Symbol[Symbol(c) for c in src_raw]
        mode, custom_hdr = spec isa Tuple ? (Symbol(spec[1]), spec[2]) : (Symbol(spec), nothing)
        mode in (:m_sd, :m_se, :m_pm_sd, :ci, :m_ci) ||
            throw(ArgumentError("Unsupported combine_cols mode :$mode. Expected :m_sd, :m_se, :m_pm_sd, :ci, or :m_ci."))
        req_len = mode === :m_ci ? 3 : 2
        length(src) == req_len ||
            throw(ArgumentError("combine_cols mode :$mode requires $req_len source columns, got $(length(src))"))
        for c in src
            c in col_set || throw(ArgumentError("combine_cols column :$c not found in selected columns $(cols)"))
            (c in absorbed || haskey(rules, c)) && throw(ArgumentError("Column :$c used in multiple combine_cols rules"))
        end
        def_hdr = if !isnothing(custom_hdr)
            _norm_text(custom_hdr)
        elseif mode === :m_sd
            _norm_text((:M, " (", :SD, ")"))
        elseif mode === :m_se
            _norm_text((:M, " (", :SE, ")"))
        elseif mode === :m_pm_sd
            _norm_text((:M, " ± ", :SD))
        elseif mode === :ci
            _norm_text(_ci_header_label(style))
        else # :m_ci
            _norm_text((:M, " [", _ci_header_label(style), "]"))
        end
        rules[src[1]] = (cols = src, mode = mode, header = def_hdr)
        for c in src[2:end]
            push!(absorbed, c)
        end
    end
    return (rules, absorbed)
end

function ReportTable(
    name::AbstractString,
    tbl;
    headers::Union{AbstractVector,Nothing} = nothing,
    columns::Union{AbstractVector{Symbol},Nothing} = nothing,
    digits::Union{Int,Dict{Symbol,Int}} = 2,
    signed_cols = Set{Symbol}(),
    p_cols = Set{Symbol}(),
    bounded_cols = Set{Symbol}(),
    int_cols = Set{Symbol}(),
    pct_cols = Set{Symbol}(),
    star_cols = Set{Symbol}(),
    p_stars::Union{Bool,Symbol} = false,
    group_col::Union{Symbol,Nothing} = nothing,
    combine_cols = Pair[],
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    note = "",
    style::AbstractReportStyle = APA7(),
    kwargs...,
)
    Tables.istable(tbl) || throw(ArgumentError("Expected a Tables.jl-compatible table for ReportTable"))
    rt = Tables.rowtable(tbl)
    isempty(rt) && throw(ArgumentError("Cannot build ReportTable from an empty table"))
    all_cols = collect(Symbol, propertynames(first(rt)))
    if !isnothing(group_col)
        group_col in all_cols || throw(ArgumentError("`group_col` :$group_col not found in table"))
    end
    cols = isnothing(columns) ? [c for c in all_cols if c !== group_col] : [c for c in collect(Symbol, columns) if c !== group_col]
    isempty(cols) && throw(ArgumentError("No columns left to display in ReportTable"))

    rules, absorbed = _parse_combine_rules(combine_cols, cols, style)
    # Build output column descriptors (either a single column or a combine rule)
    specs = Any[]
    for c in cols
        c in absorbed && continue
        if haskey(rules, c)
            push!(specs, (:combine, rules[c]))
        else
            push!(specs, (:single, c))
        end
    end

    base_hdrs = if isnothing(headers)
        TableText[sp[1] === :combine ? sp[2].header : _norm_text(string(sp[2])) for sp in specs]
    else
        length(headers) == length(specs) || throw(ArgumentError("headers length ($(length(headers))) must match output columns ($(length(specs)))"))
        TableText[_norm_text(h) for h in headers]
    end

    s_set = Set{Symbol}(signed_cols)
    p_set = Set{Symbol}(p_cols)
    b_set = Set{Symbol}(bounded_cols)
    i_set = Set{Symbol}(int_cols)
    pct_set = Set{Symbol}(pct_cols)
    st_set = Set{Symbol}(star_cols)
    stars_mode = _check_stars_mode(p_stars)

    insert_star_after = Bool[stars_mode === :column && sp[1] === :single && (sp[2] in p_set) for sp in specs]
    hdrs = TableText[]
    al = isnothing(align) ? nothing : Symbol[]
    if !isnothing(align) && length(align) != length(specs)
        al = collect(align)
    end
    for (i, sp) in enumerate(specs)
        push!(hdrs, base_hdrs[i])
        if !isnothing(align) && length(align) == length(specs)
            push!(al, align[i])
        end
        if insert_star_after[i]
            push!(hdrs, "")
            if !isnothing(align) && length(align) == length(specs)
                push!(al, :l)
            end
        end
    end
    if isnothing(al)
        al = vcat([:l], fill(:r, length(hdrs) - 1))
        col_pos = 0
        for (i, sp) in enumerate(specs)
            col_pos += 1
            if sp[1] === :single && (sp[2] in st_set)
                al[col_pos] = :l
            end
            if insert_star_after[i]
                col_pos += 1
                al[col_pos] = :l
            end
        end
    end

    col_dig(c) = digits isa Dict ? get(digits, c, 2) : digits
    rows = Vector{Any}()
    ind = Bool[]
    last_grp = nothing
    for r in rt
        if !isnothing(group_col)
            gv = string(getproperty(r, group_col))
            if gv != last_grp
                push!(rows, TableGroupRow(gv))
                push!(ind, false)
                last_grp = gv
            end
        end
        cells = Any[]
        for (i, sp) in enumerate(specs)
            if sp[1] === :combine
                rule = sp[2]
                vals = [getproperty(r, sc) for sc in rule.cols]
                if any(v -> ismissing(v) || isnothing(v), vals)
                    push!(cells, nothing)
                else
                    d = col_dig(rule.cols[1])
                    sgn = rule.cols[1] in s_set
                    if rule.mode === :m_sd || rule.mode === :m_se
                        push!(cells, _stat_pair_cell(vals[1], vals[2]; digits = d, signed = sgn))
                    elseif rule.mode === :m_pm_sd
                        push!(cells, _pm_cell(vals[1], vals[2]; digits = d, signed = sgn))
                    elseif rule.mode === :ci
                        push!(cells, _ci_cell(vals[1], vals[2]; digits = d, signed = sgn))
                    else # :m_ci
                        push!(cells, _m_ci_cell(vals[1], vals[2], vals[3]; digits = d, signed = sgn))
                    end
                end
            else
                c = sp[2]
                v = getproperty(r, c)
                if ismissing(v) || isnothing(v)
                    push!(cells, nothing)
                    insert_star_after[i] && push!(cells, "")
                elseif c in st_set && v isa Real
                    push!(cells, _num_cell(v; is_stars = true))
                elseif c in i_set && v isa Real
                    push!(cells, _num_cell(v; is_int = true))
                    insert_star_after[i] && push!(cells, "")
                elseif c in pct_set && v isa Real
                    push!(cells, _num_cell(v; digits = col_dig(c), signed = (c in s_set), is_pct = true))
                    insert_star_after[i] && push!(cells, "")
                elseif v isa AbstractFloat
                    is_p_col = c in p_set
                    push!(cells, _num_cell(
                        v;
                        digits = col_dig(c),
                        signed = (c in s_set),
                        is_p = is_p_col,
                        bounded = (c in b_set),
                        attach_stars = (is_p_col && stars_mode === :attach),
                    ))
                    insert_star_after[i] && push!(cells, _num_cell(v; is_stars = true))
                elseif v isa Symbol
                    push!(cells, string(v))
                    insert_star_after[i] && push!(cells, "")
                else
                    push!(cells, v)
                    insert_star_after[i] && push!(cells, "")
                end
            end
        end
        push!(rows, cells)
        push!(ind, !isnothing(group_col))
    end

    has_stars = !isempty(st_set) || (stars_mode !== :none && !isempty(p_set))
    resolved_note = note === :auto ? (has_stars ? _join_note_sentences([_stars_note_parts(style)]) : "") : note
    return ReportTable(name, hdrs, rows; align = al, indent_rows = ind, note = resolved_note, kwargs...)
end

# ── Shared regression & multi-model table builders (used by GLM & MixedModels exts) ─────

function _model_table_spec(m, level::Real)
    throw(ArgumentError(
        "No ReportTable builder for $(typeof(m)). Load the corresponding package extension " *
        "(AnovaFun, GLM, or MixedModels) or construct ReportTable(headers, rows) explicitly.",
    ))
end

function _build_regression_table(
    name::AbstractString,
    spec;
    include_intercept::Bool = true,
    coef_map::Union{AbstractDict,Nothing} = nothing,
    include_ci::Bool = true,
    show_or::Union{Bool,Symbol} = :auto,
    show_exp::Union{Bool,Symbol} = :auto,
    include_stars::Union{Bool,Symbol} = false,
    digits::Union{Int,Nothing} = nothing,
    signed::Bool = false,
    caption = "",
    label::AbstractString = "",
    note = :auto,
    style::AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
)::ReportTable
    stars_mode = _check_stars_mode(include_stars)
    exp_lbl = hasproperty(spec, :exp_label) ? spec.exp_label : (spec.is_logit ? :OR : nothing)
    show_ratio_opt = show_exp !== :auto ? show_exp : show_or
    use_exp = show_ratio_opt === :auto ? !isnothing(exp_lbl) : (Bool(show_ratio_opt) && !isnothing(exp_lbl))
    has_ci = include_ci && any(t -> haskey(t.second, "ci_low") && haskey(t.second, "ci_high"), spec.terms)
    has_exp_ci = use_exp && include_ci && any(t -> (haskey(t.second, "exp_ci_low") && haskey(t.second, "exp_ci_high")) ||
                                                   (haskey(t.second, "or_ci_low") && haskey(t.second, "or_ci_high")), spec.terms)

    hdrs = Any["Term", :b]
    al = Symbol[:l, :r]
    push!(hdrs, :SE); push!(al, :r)
    if spec.stat_kind === :t && !isnothing(spec.df)
        push!(hdrs, :t => spec.df); push!(al, :r)
    else
        push!(hdrs, spec.stat_kind); push!(al, :r)
    end
    push!(hdrs, :p); push!(al, :r)
    if stars_mode === :column
        push!(hdrs, ""); push!(al, :l)
    end
    if has_ci && !use_exp
        push!(hdrs, _ci_header_label(style)); push!(al, :r)
    end
    if use_exp
        push!(hdrs, exp_lbl); push!(al, :r)
        if has_exp_ci
            push!(hdrs, _ci_header_label(style; prefix = string(exp_lbl))); push!(al, :r)
        end
    end

    rows = Any[]
    for (nm, raw) in spec.terms
        (!include_intercept && nm == "(Intercept)") && continue
        disp_nm = (!isnothing(coef_map) && haskey(coef_map, nm)) ? coef_map[nm] : nm
        p_v = Float64(raw["p"])
        row = Any[
            disp_nm,
            _num_cell(raw["b"]; digits = digits, digits_kind = "stat", signed = signed),
            _num_cell(raw["se"]; digits = digits, digits_kind = "stat"),
            _num_cell(raw["stat"]; digits_kind = "stat"),
            _num_cell(p_v; is_p = true, attach_stars = (stars_mode === :attach)),
        ]
        stars_mode === :column && push!(row, _num_cell(p_v; is_stars = true))
        if has_ci && !use_exp
            if haskey(raw, "ci_low") && haskey(raw, "ci_high")
                push!(row, _ci_cell(raw["ci_low"], raw["ci_high"]; digits = digits, digits_kind = "stat", signed = signed))
            else
                push!(row, nothing)
            end
        end
        if use_exp
            ev = get(raw, "exp_b", get(raw, "or", nothing))
            push!(row, isnothing(ev) ? nothing : _num_cell(ev; digits_kind = "es"))
            if has_exp_ci
                elo = get(raw, "exp_ci_low", get(raw, "or_ci_low", nothing))
                ehi = get(raw, "exp_ci_high", get(raw, "or_ci_high", nothing))
                if !isnothing(elo) && !isnothing(ehi)
                    push!(row, _ci_cell(elo, ehi; digits_kind = "es"))
                else
                    push!(row, nothing)
                end
            end
        end
        push!(rows, row)
    end

    resolved_note = if note === :auto
        sentences = Vector{Any}[]
        ctx_t = RenderContext(style, :text)
        fit_parts = Any[:N, " = $(fmt_int(ctx_t, spec.n_obs))"]
        if !isnothing(spec.r2)
            push!(fit_parts, ", ", :R2, " = $(fmt_num(ctx_t, spec.r2; digits = style_config(style).eta_digits, bounded = true))")
        end
        if !isnothing(spec.adj_r2)
            push!(fit_parts, ", ", :R2_adj, " = $(fmt_num(ctx_t, spec.adj_r2; digits = style_config(style).eta_digits, bounded = true))")
        end
        push!(fit_parts, ".")
        push!(sentences, fit_parts)
        stars_mode !== :none && push!(sentences, _stars_note_parts(style))
        _join_note_sentences(sentences)
    else
        note
    end

    return ReportTable(
        name, hdrs, rows;
        align = isnothing(align) ? al : align,
        caption = caption, label = label, note = resolved_note,
        kwargs...,
    )
end

function _build_multimodel_table(
    name::AbstractString,
    labeled_models::AbstractVector{<:Pair{<:AbstractString}};
    include_intercept::Bool = true,
    coef_map::Union{AbstractDict,Nothing} = nothing,
    include_stars::Union{Bool,Symbol} = :attach,
    include_fit::Bool = true,
    digits::Union{Int,Nothing} = nothing,
    signed::Bool = false,
    caption = "",
    label::AbstractString = "",
    note = :auto,
    style::AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
)::ReportTable
    isempty(labeled_models) && throw(ArgumentError("Multi-model ReportTable requires at least one model"))
    stars_mode = _check_stars_mode(include_stars)
    stars_mode === :column && throw(ArgumentError("Multi-model ReportTable supports `include_stars = false` or `:attach` (not `:column`)."))

    level = style_config(style).ci_level
    labels = String[String(first(pr)) for pr in labeled_models]
    specs = [_model_table_spec(last(pr), level) for pr in labeled_models]
    term_maps = [Dict{String,OrderedDict{String,Any}}(nm => raw for (nm, raw) in sp.terms) for sp in specs]

    all_terms = String[]
    for sp in specs
        for (nm, _) in sp.terms
            (!include_intercept && nm == "(Intercept)") && continue
            nm in all_terms || push!(all_terms, nm)
        end
    end

    hdrs = Any["Term", labels...]
    subh = Any["", fill((:b, " (", :SE, ")"), length(specs))...]
    al = vcat([:l], fill(:r, length(specs)))

    rows = Any[]
    ind = Bool[]
    for nm in all_terms
        disp_nm = (!isnothing(coef_map) && haskey(coef_map, nm)) ? coef_map[nm] : nm
        row = Any[disp_nm]
        for tm in term_maps
            if haskey(tm, nm)
                raw = tm[nm]
                push!(row, _stat_pair_cell(
                    raw["b"], raw["se"];
                    digits = digits, digits_kind = "stat", signed = signed,
                    p_val = raw["p"], attach_stars = (stars_mode === :attach),
                ))
            else
                push!(row, nothing)
            end
        end
        push!(rows, row)
        push!(ind, false)
    end

    if include_fit
        push!(rows, TableGroupRow("Model fit"))
        push!(ind, false)
        push!(rows, Any[:N, [sp.n_obs for sp in specs]...]); push!(ind, true)
        if any(sp -> !isnothing(sp.r2), specs)
            push!(rows, Any[:R2, [isnothing(sp.r2) ? nothing : _num_cell(sp.r2; digits_kind = "eta", bounded = true) for sp in specs]...])
            push!(ind, true)
        end
        if any(sp -> !isnothing(sp.adj_r2), specs)
            push!(rows, Any[:R2_adj, [isnothing(sp.adj_r2) ? nothing : _num_cell(sp.adj_r2; digits_kind = "eta", bounded = true) for sp in specs]...])
            push!(ind, true)
        end
        if any(sp -> !isnothing(sp.aic), specs)
            push!(rows, Any["AIC", [isnothing(sp.aic) ? nothing : _num_cell(sp.aic; digits = 1) for sp in specs]...])
            push!(ind, true)
        end
    end

    resolved_note = if note === :auto
        sentences = Vector{Any}[Any["Values are ", :b, " (", :SE, ")."]]
        stars_mode !== :none && push!(sentences, _stars_note_parts(style))
        _join_note_sentences(sentences)
    else
        note
    end

    return ReportTable(
        name, hdrs, rows;
        subheaders = subh,
        align = isnothing(align) ? al : align,
        indent_rows = ind,
        caption = caption, label = label, note = resolved_note,
        kwargs...,
    )
end

ReportTable(models::AbstractVector{<:Pair{<:AbstractString}}; kwargs...) = ReportTable("", models; kwargs...)
function ReportTable(name::AbstractString, models::AbstractVector{<:Pair{<:AbstractString}}; kwargs...)
    return _build_multimodel_table(name, models; kwargs...)
end

function _build_lrt_table(
    name::AbstractString,
    lrt,
    mnames::Vector{String};
    include_stars::Union{Bool,Symbol} = false,
    caption = "",
    label::AbstractString = "",
    note = :auto,
    style::AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
)::ReportTable
    n_models = length(mnames)
    n_models >= 2 || throw(ArgumentError("Likelihood-ratio test requires at least 2 models"))
    stars_mode = _check_stars_mode(include_stars)

    hdrs = Any["Model", :df, ("Δ", :df), "LogLik", "Deviance", :chisq, :p]
    al = Symbol[:l, :r, :r, :r, :r, :r, :r]
    if stars_mode === :column
        push!(hdrs, ""); push!(al, :l)
    end

    rows = Any[]
    for i in 1:n_models
        row = Any[
            mnames[i],
            _num_cell(lrt.dof[i]; is_int = true),
            i == 1 ? nothing : _num_cell(lrt.dof[i] - lrt.dof[i - 1]; is_int = true),
            _num_cell(lrt.loglikelihood[i]; digits = 1),
            _num_cell(lrt.deviance[i]; digits = 1),
        ]
        if i == 1
            push!(row, nothing, nothing)
            stars_mode === :column && push!(row, "")
        else
            chi = 2.0 * abs(Float64(lrt.loglikelihood[i]) - Float64(lrt.loglikelihood[i - 1]))
            pv = Float64(lrt.pval[i])
            push!(row, _num_cell(chi; digits_kind = "stat"))
            push!(row, _num_cell(pv; is_p = true, attach_stars = (stars_mode === :attach)))
            stars_mode === :column && push!(row, _num_cell(pv; is_stars = true))
        end
        push!(rows, row)
    end

    resolved_note = if note === :auto
        ctx_t = RenderContext(style, :text)
        sentences = Vector{Any}[Any[:N, " = $(fmt_int(ctx_t, lrt.nobs))."]]
        stars_mode !== :none && push!(sentences, _stars_note_parts(style))
        _join_note_sentences(sentences)
    else
        note
    end

    return ReportTable(
        name, hdrs, rows;
        align = isnothing(align) ? al : align,
        caption = caption, label = label, note = resolved_note,
        kwargs...,
    )
end

# ── Target-agnostic text rendering ──────────────────────────────────────────────────────

function _is_empty_text(x)::Bool
    isnothing(x) && return true
    x isa AbstractString && return isempty(x)
    x isa RichText && return all(_is_empty_text, x.parts)
    x isa RawTarget && return isempty(x.targets)
    return false
end

function _render_raw_target(rt::RawTarget, target::Symbol)::String
    haskey(rt.targets, target) && return rt.targets[target]
    haskey(rt.targets, :text) && return rt.targets[:text]
    haskey(rt.targets, :markdown) && return rt.targets[:markdown]
    return first(values(rt.targets))
end

function _render_sym(s::Sym, ctx::RenderContext)::String
    nm = (s.name === :p && ctx.cfg.p_uppercase) ? :P : s.name
    inner = isnothing(s.df) ? symbol_markup(nm, ctx.target) : sym_with_df(ctx, nm, s.df)
    return math_wrap(ctx, inner)
end

function _missing_ref_placeholder(key::String, ctx::RenderContext)::String
    t = ctx.target
    t === :latex && return "\\textbf{??\\texttt{\\detokenize{$(key)}}??}"
    t === :typst && return "#strong[??$(escape_text(ctx, key))??]"
    t === :markdown && return "**??$(escape_text(ctx, key))??**"
    t === :html && return "<strong>??$(escape_text(ctx, key))??</strong>"
    return "??$(key)??"
end

function _resolve_ref(
    ref::ReportRef,
    store::Union{ReportStore,Nothing},
    ctx::RenderContext,
    missing_ref::Symbol,
    tname::String,
)::String
    if isnothing(store)
        missing_ref === :placeholder && return _missing_ref_placeholder(ref.key, ctx)
        throw(ArgumentError("ReportStore required to resolve ReportRef(\"$(ref.key)\")"))
    end
    val = _resolve_key(store, ref.key, ctx.style, ctx.target)
    !isnothing(val) && return val
    if missing_ref === :placeholder
        @warn "ReportFun: table '$(tname)' references missing key '$(ref.key)'; rendering placeholder until updated" maxlog = 1
        return _missing_ref_placeholder(ref.key, ctx)
    end
    throw(KeyError("Report key '$(ref.key)' not found in ReportStore"))
end

function _render_text(
    x,
    store::Union{ReportStore,Nothing},
    ctx::RenderContext;
    single_line::Bool = false,
    missing_ref::Symbol = :error,
    tname::String = "",
)::String
    out = if x isa AbstractString
        escape_text(ctx, x)
    elseif x isa Symbol
        _render_sym(Sym(x), ctx)
    elseif x isa Sym
        _render_sym(x, ctx)
    elseif x isa RawTarget
        _render_raw_target(x, ctx.target)
    elseif x isa ReportRef
        _resolve_ref(x, store, ctx, missing_ref, tname)
    elseif x isa RichText
        join((_render_text(p, store, ctx; single_line = single_line, missing_ref = missing_ref, tname = tname) for p in x.parts), "")
    else
        escape_text(ctx, string(x))
    end
    return single_line ? replace(out, '\n' => ' ') : out
end

function _cell_get(c, k::Symbol, default)
    if c isa NamedTuple
        return hasproperty(c, k) ? getproperty(c, k) : default
    else
        return get(c, string(k), default)
    end
end

function _resolve_cell_digits(cfg::CustomStyle, d, kind)::Int
    !isnothing(d) && return Int(d)
    ks = isnothing(kind) ? "stat" : string(kind)
    ks == "desc" && return cfg.desc_digits
    ks == "eta" && return cfg.eta_digits
    ks == "es" && return cfg.es_digits
    ks == "df" && return cfg.df_digits
    ks == "p" && return cfg.p_digits
    return cfg.stat_digits
end

function _siunitx_cell(ctx::RenderContext, s::String)::String
    startswith(s, "\\multicolumn{") && return s
    isempty(s) && return "{}"
    unwrapped = (startswith(s, "\$") && endswith(s, "\$") && count(==('$'), s) == 2) ? s[2:(end - 1)] : s
    tsep = _thousands_sep(ctx)
    clean = isempty(tsep) ? unwrapped : replace(unwrapped, tsep => "")
    clean = replace(clean, "{,}" => ",")
    if occursin(r"^(?:[<>]\s*)?[+-]?(?:\d+(?:[.,]\d+)?|[.,]\d+)$", clean)
        return clean
    end
    return "{$(s)}"
end

function _render_cell(
    c,
    col_align::Symbol,
    store::Union{ReportStore,Nothing},
    ctx::RenderContext;
    missing_ref::Symbol = :error,
    tname::String = "",
)::String
    t = ctx.target
    dash() = t === :latex ? (col_align === :l ? "---" : "\\multicolumn{1}{c}{---}") : (t === :html ? "&mdash;" : "—")
    raw_out = if isnothing(c) || ismissing(c)
        dash()
    elseif c isa ReportRef
        _resolve_ref(c, store, ctx, missing_ref, tname)
    elseif c isa Union{Sym,RichText,RawTarget}
        _render_text(c, store, ctx; single_line = (t === :markdown), missing_ref = missing_ref, tname = tname)
    elseif (c isa NamedTuple && hasproperty(c, :__num__)) || (c isa AbstractDict && haskey(c, "__num__"))
        v = Float64(_cell_get(c, :__num__, NaN))
        if isnan(v)
            dash()
        elseif Bool(_cell_get(c, :is_stars, false))
            fmt_stars(ctx, v; superscript = false)
        elseif Bool(_cell_get(c, :is_int, false))
            fmt_int(ctx, v)
        elseif Bool(_cell_get(c, :is_df, false))
            fmt_df(ctx, v)
        elseif Bool(_cell_get(c, :is_pct, false))
            d = _resolve_cell_digits(ctx.cfg, _cell_get(c, :digits, nothing), "desc")
            s = fmt_num(ctx, v; digits = d, signed = Bool(_cell_get(c, :signed, false)), thousands = false)
            _fmt_val_unit(ctx, s, "%")
        elseif Bool(_cell_get(c, :is_p, false))
            base = fmt_p(ctx, v).cell
            Bool(_cell_get(c, :attach_stars, false)) ? base * fmt_stars(ctx, v; superscript = true) : base
        else
            d = _resolve_cell_digits(ctx.cfg, _cell_get(c, :digits, nothing), _cell_get(c, :digits_kind, nothing))
            s = fmt_num(ctx, v; digits = d, bounded = Bool(_cell_get(c, :bounded, false)), signed = Bool(_cell_get(c, :signed, false)))
            base = cell(ctx, s)
            if Bool(_cell_get(c, :attach_stars, false))
                pv = _cell_get(c, :p_val, nothing)
                isnothing(pv) ? base : base * fmt_stars(ctx, Float64(pv); superscript = true)
            else
                base
            end
        end
    elseif c isa AbstractDict && haskey(c, "__df_pair__")
        pair = c["__df_pair__"]
        d1, d2 = Float64(pair[1]), Float64(pair[2])
        (isnan(d1) || isnan(d2)) ? dash() : "$(fmt_df(ctx, d1)), $(fmt_df(ctx, d2))"
    elseif c isa AbstractDict && haskey(c, "__ci__")
        pair = c["__ci__"]
        lo, hi = Float64(pair[1]), Float64(pair[2])
        if isnan(lo) || isnan(hi)
            dash()
        else
            d = _resolve_cell_digits(ctx.cfg, get(c, "digits", nothing), get(c, "digits_kind", nothing))
            fmt_ci(
                ctx, lo, hi;
                digits = d,
                bounded = Bool(get(c, "bounded", false)),
                signed = Bool(get(c, "signed", false)),
                unit = String(get(c, "unit", "")),
                prefix = Bool(get(c, "prefix", false)),
            )
        end
    elseif c isa AbstractDict && haskey(c, "__stat_pair__")
        pair = c["__stat_pair__"]
        a, b = Float64(pair[1]), Float64(pair[2])
        if isnan(a)
            dash()
        else
            d = _resolve_cell_digits(ctx.cfg, get(c, "digits", nothing), get(c, "digits_kind", "desc"))
            a_s = cell(ctx, fmt_num(ctx, a; digits = d, signed = Bool(get(c, "signed", false))))
            if Bool(get(c, "attach_stars", false))
                pv = get(c, "p_val", nothing)
                isnothing(pv) || (a_s *= fmt_stars(ctx, Float64(pv); superscript = true))
            end
            isnan(b) ? a_s : "$(a_s) ($(cell(ctx, fmt_num(ctx, b; digits = d))))"
        end
    elseif c isa AbstractDict && haskey(c, "__pm__")
        pair = c["__pm__"]
        m_v, s_v = Float64(pair[1]), Float64(pair[2])
        if isnan(m_v)
            dash()
        else
            d = _resolve_cell_digits(ctx.cfg, get(c, "digits", nothing), get(c, "digits_kind", "desc"))
            m_s = fmt_num(ctx, m_v; digits = d, signed = Bool(get(c, "signed", false)))
            isnan(s_v) ? cell(ctx, m_s) : _fmt_pm_str(ctx, m_s, fmt_num(ctx, s_v; digits = d), "")
        end
    elseif c isa AbstractDict && haskey(c, "__m_ci__")
        triple = c["__m_ci__"]
        m_v, lo, hi = Float64(triple[1]), Float64(triple[2]), Float64(triple[3])
        if isnan(m_v)
            dash()
        else
            d = _resolve_cell_digits(ctx.cfg, get(c, "digits", nothing), get(c, "digits_kind", "desc"))
            sgn = Bool(get(c, "signed", false))
            m_s = cell(ctx, fmt_num(ctx, m_v; digits = d, signed = sgn))
            (isnan(lo) || isnan(hi)) ? m_s : "$(m_s) $(fmt_ci(ctx, lo, hi; digits = d, signed = sgn, prefix = false))"
        end
    elseif c isa AbstractDict && haskey(c, "__ref_stars__")
        keys_pair = c["__ref_stars__"]
        val_k, entry_k = String(keys_pair[1]), String(keys_pair[2])
        base = _resolve_ref(ReportRef(val_k), store, ctx, missing_ref, tname)
        if !isnothing(store) && haskey(store.entries, entry_k)
            pv = _optf(store.entries[entry_k].raw, "p")
            isnothing(pv) ? base : base * fmt_stars(ctx, pv; superscript = true)
        else
            base
        end
    elseif c isa Integer && !(c isa Bool)
        fmt_int(ctx, c)
    elseif c isa AbstractFloat
        isnan(c) && return dash()
        cell(ctx, fmt_num(ctx, c; digits = ctx.cfg.stat_digits))
    else
        s = escape_text(ctx, string(c))
        t === :markdown ? replace(s, '\n' => ' ') : s
    end

    return (t === :latex && col_align === :S) ? _siunitx_cell(ctx, raw_out) : raw_out
end

"""
    render_table(table_name::AbstractString; style = nothing, target::Symbol = :latex, kwargs...) -> String
    render_table(store::ReportStore, table_name::AbstractString; style = store.style, target::Symbol = :latex, kwargs...) -> String
    render_table(table::ReportTable, store = nothing; style = APA7(), target::Symbol = :latex,
                 floating = nothing, only_contents = nothing, environment = nothing,
                 two_column = nothing, landscape = nothing, placement = nothing,
                 font_size = :unset) -> String

Render `table` as LaTeX (`booktabs` + `threeparttable` / `longtable`), Markdown/Quarto, or Typst markup.
When called with just `table_name`, looks up the table in the active store (`report()`).
LaTeX layout keywords override the options stored on `table.latex_options`.
"""
function render_table(
    table_name::AbstractString;
    style::Union{AbstractReportStyle,Nothing} = nothing,
    target::Symbol = :latex,
    kwargs...,
)::String
    sess = _active_session()
    st = sess.store
    k = String(table_name)
    if !haskey(st.tables, k)
        pk = _apply_prefix(sess, k)
        haskey(st.tables, pk) && (k = pk)
    end
    return render_table(st, k; style = isnothing(style) ? st.style : style, target = target, kwargs...)
end

function render_table(
    store::ReportStore,
    table_name::AbstractString;
    style::AbstractReportStyle = store.style,
    target::Symbol = :latex,
    kwargs...,
)::String
    haskey(store.tables, String(table_name)) || throw(KeyError("Table '$table_name' not found in ReportStore"))
    return render_table(store.tables[String(table_name)], store; style = style, target = target, kwargs...)
end

function _merge_latex_options(
    base::LatexTableOptions;
    floating::Union{Bool,Nothing} = nothing,
    only_contents::Union{Bool,Nothing} = nothing,
    environment::Union{Symbol,Nothing} = nothing,
    two_column::Union{Bool,Nothing} = nothing,
    landscape::Union{Bool,Nothing} = nothing,
    placement::Union{AbstractString,Nothing} = nothing,
    font_size = :unset,
)::LatexTableOptions
    fs = font_size === :unset ? base.font_size : _norm_font_size(font_size)
    return _validate_latex_options(LatexTableOptions(
        floating = isnothing(floating) ? base.floating : floating,
        only_contents = isnothing(only_contents) ? base.only_contents : only_contents,
        environment = isnothing(environment) ? base.environment : environment,
        two_column = isnothing(two_column) ? base.two_column : two_column,
        landscape = isnothing(landscape) ? base.landscape : landscape,
        placement = isnothing(placement) ? base.placement : String(placement),
        font_size = fs,
    ))
end

function render_table(
    table::ReportTable,
    store::Union{ReportStore,Nothing} = nothing;
    style::AbstractReportStyle = isnothing(store) ? APA7() : store.style,
    target::Symbol = :latex,
    missing_ref::Symbol = :error,
    floating::Union{Bool,Nothing} = nothing,
    only_contents::Union{Bool,Nothing} = nothing,
    environment::Union{Symbol,Nothing} = nothing,
    two_column::Union{Bool,Nothing} = nothing,
    landscape::Union{Bool,Nothing} = nothing,
    placement::Union{AbstractString,Nothing} = nothing,
    font_size = :unset,
)::String
    ncols = length(table.headers)
    if target === :latex
        lopts = _merge_latex_options(
            table.latex_options;
            floating = floating, only_contents = only_contents, environment = environment,
            two_column = two_column, landscape = landscape, placement = placement, font_size = font_size,
        )
        return _render_table_latex(table, store, style, ncols, lopts; missing_ref = missing_ref)
    elseif target === :markdown
        return _render_table_markdown(table, store, style, ncols; missing_ref = missing_ref)
    elseif target === :typst
        return _render_table_typst(table, store, style, ncols; missing_ref = missing_ref)
    elseif target === :html
        return _render_table_html(table, store, style, ncols; missing_ref = missing_ref)
    elseif target === :text
        return _render_table_text(table, store, style, ncols; missing_ref = missing_ref)
    else
        throw(ArgumentError("Unsupported table target :$target. Expected :latex, :markdown, :typst, :html, or :text."))
    end
end

function _spanner_at(spanners::Vector{Pair{TableText,UnitRange{Int}}}, col::Int)
    for sp in spanners
        first(last(sp)) == col && return sp
    end
    return nothing
end

function _latex_header_lines(table::ReportTable, store, ctx::RenderContext, ncols::Int; missing_ref::Symbol = :error)::Vector{String}
    tname = table.name
    lines = String[]
    if !isempty(table.spanners)
        sp_cells = String[]
        c = 1
        while c <= ncols
            sp = _spanner_at(table.spanners, c)
            if !isnothing(sp)
                lbl, rng = first(sp), last(sp)
                ls = _render_text(lbl, store, ctx; missing_ref = missing_ref, tname = tname)
                push!(sp_cells, "\\multicolumn{$(length(rng))}{c}{$(ls)}")
                c = last(rng) + 1
            else
                push!(sp_cells, "")
                c += 1
            end
        end
        push!(lines, join(sp_cells, " & ") * " \\\\")
        push!(lines, join(["\\cmidrule(lr){$(first(last(sp)))-$(last(last(sp)))}" for sp in table.spanners], " "))
    end
    hdr_cells = [
        begin
            hs = _render_text(table.headers[i], store, ctx; missing_ref = missing_ref, tname = tname)
            i == 1 && table.align[1] === :l ? hs : "\\multicolumn{1}{c}{$(hs)}"
        end
        for i in 1:ncols
    ]
    push!(lines, join(hdr_cells, " & ") * " \\\\")
    if !isnothing(table.subheaders)
        sub_cells = [
            if _is_empty_text(table.subheaders[i])
                ""
            else
                shs = _render_text(table.subheaders[i], store, ctx; missing_ref = missing_ref, tname = tname)
                i == 1 && table.align[1] === :l ? shs : "\\multicolumn{1}{c}{$(shs)}"
            end
            for i in 1:ncols
        ]
        push!(lines, join(sub_cells, " & ") * " \\\\")
    end
    return lines
end

function _latex_body_lines(table::ReportTable, store, ctx::RenderContext, ncols::Int; missing_ref::Symbol = :error)::Vector{String}
    tname = table.name
    lines = String[]
    seen_group = false
    for (r_idx, r) in enumerate(table.rows)
        if r isa TableGroupRow
            if seen_group && r.add_space
                push!(lines, "\\addlinespace")
            end
            push!(lines, "\\multicolumn{$(ncols)}{@{}l}{\\textit{$(_render_text(r.label, store, ctx; missing_ref = missing_ref, tname = tname))}} \\\\")
            seen_group = true
        else
            cells = [_render_cell(r[c], table.align[c], store, ctx; missing_ref = missing_ref, tname = tname) for c in 1:ncols]
            if table.indent_rows[r_idx]
                cells[1] = "\\quad " * cells[1]
            end
            push!(lines, join(cells, " & ") * " \\\\")
        end
    end
    return lines
end

function _render_table_latex(
    table::ReportTable,
    store,
    style,
    ncols::Int,
    lopts::LatexTableOptions;
    missing_ref::Symbol = :error,
)::String
    ctx = RenderContext(style, :latex)
    tname = table.name
    colspec = "@{}" * join(string.(table.align), "") * "@{}"
    hdr_lines = _latex_header_lines(table, store, ctx, ncols; missing_ref = missing_ref)
    body_lines = _latex_body_lines(table, store, ctx, ncols; missing_ref = missing_ref)

    buf = IOBuffer()

    if lopts.only_contents
        println(buf, "\\toprule")
        for l in hdr_lines
            println(buf, l)
        end
        println(buf, "\\midrule")
        for l in body_lines
            println(buf, l)
        end
        print(buf, "\\bottomrule")
        return String(take!(buf))
    end

    if lopts.environment === :longtable
        lopts.landscape && println(buf, "\\begin{landscape}")
        !isnothing(lopts.font_size) && println(buf, "{\\$(lopts.font_size)")
        println(buf, "\\begin{longtable}{$(colspec)}")
        if !_is_empty_text(table.caption) || !isempty(table.label)
            cap = _is_empty_text(table.caption) ? "" : "\\caption{$(_render_text(table.caption, store, ctx; missing_ref = missing_ref, tname = tname))}"
            lbl = isempty(table.label) ? "" : "\\label{$(table.label)}"
            println(buf, "  $(cap)$(lbl) \\\\")
        end
        println(buf, "  \\toprule")
        for l in hdr_lines
            println(buf, "  ", l)
        end
        println(buf, "  \\midrule")
        println(buf, "  \\endfirsthead")
        println(buf, "  \\multicolumn{$(ncols)}{@{}l}{\\textit{(continued)}} \\\\")
        println(buf, "  \\toprule")
        for l in hdr_lines
            println(buf, "  ", l)
        end
        println(buf, "  \\midrule")
        println(buf, "  \\endhead")
        println(buf, "  \\midrule")
        println(buf, "  \\multicolumn{$(ncols)}{r@{}}{\\textit{(continued on next page)}} \\\\")
        println(buf, "  \\endfoot")
        println(buf, "  \\bottomrule")
        if !_is_empty_text(table.note)
            note_s = _render_text(table.note, store, ctx; missing_ref = missing_ref, tname = tname)
            nlbl = escape_text(ctx, ctx.cfg.note_label)
            println(buf, "  \\addlinespace")
            println(buf, "  \\multicolumn{$(ncols)}{@{}p{\\dimexpr\\linewidth-2\\tabcolsep\\relax}}{\\footnotesize \\textit{$(nlbl)} $(note_s)} \\\\")
        end
        println(buf, "  \\endlastfoot")
        for l in body_lines
            println(buf, "  ", l)
        end
        print(buf, "\\end{longtable}")
        !isnothing(lopts.font_size) && print(buf, "\n}")
        lopts.landscape && print(buf, "\n\\end{landscape}")
        return String(take!(buf))
    end

    if !lopts.floating
        println(buf, "\\begin{tabular}{$(colspec)}")
        println(buf, "  \\toprule")
        for l in hdr_lines
            println(buf, "  ", l)
        end
        println(buf, "  \\midrule")
        for l in body_lines
            println(buf, "  ", l)
        end
        println(buf, "  \\bottomrule")
        print(buf, "\\end{tabular}")
        return String(take!(buf))
    end

    env = (lopts.landscape ? "sidewaystable" : "table") * (lopts.two_column ? "*" : "")
    pl = isempty(lopts.placement) ? "" : "[$(lopts.placement)]"
    println(buf, "\\begin{$(env)}$(pl)")
    println(buf, "  \\centering")
    println(buf, "  \\begin{threeparttable}")
    !_is_empty_text(table.caption) && println(buf, "    \\caption{$(_render_text(table.caption, store, ctx; missing_ref = missing_ref, tname = tname))}")
    !isempty(table.label) && println(buf, "    \\label{$(table.label)}")
    !isnothing(lopts.font_size) && println(buf, "    \\$(lopts.font_size)")
    println(buf, "    \\begin{tabular}{$(colspec)}")
    println(buf, "      \\toprule")
    for l in hdr_lines
        println(buf, "      ", l)
    end
    println(buf, "      \\midrule")
    for l in body_lines
        println(buf, "      ", l)
    end
    println(buf, "      \\bottomrule")
    println(buf, "    \\end{tabular}")
    if !_is_empty_text(table.note)
        note_s = _render_text(table.note, store, ctx; missing_ref = missing_ref, tname = tname)
        nlbl = escape_text(ctx, ctx.cfg.note_label)
        if table.note_macro === :tablenote
            println(buf, "    \\tablenote{$(note_s)}")
        else
            println(buf, "    \\begin{tablenotes}[para,flushleft]")
            println(buf, "      \\footnotesize \\textit{$(nlbl)} $(note_s)")
            println(buf, "    \\end{tablenotes}")
        end
    end
    println(buf, "  \\end{threeparttable}")
    print(buf, "\\end{$(env)}")
    return String(take!(buf))
end

function _render_table_markdown(table::ReportTable, store, style, ncols::Int; missing_ref::Symbol = :error)::String
    ctx = RenderContext(style, :markdown)
    tname = table.name
    buf = IOBuffer()
    span_prefix = fill("", ncols)
    for (lbl, rng) in table.spanners
        ls = _render_text(lbl, store, ctx; single_line = true, missing_ref = missing_ref, tname = tname)
        for c in rng
            span_prefix[c] = "$(ls): "
        end
    end
    hdrs = if isnothing(table.subheaders)
        [span_prefix[i] * _render_text(table.headers[i], store, ctx; single_line = true, missing_ref = missing_ref, tname = tname) for i in 1:ncols]
    else
        [
            begin
                hs = span_prefix[i] * _render_text(table.headers[i], store, ctx; single_line = true, missing_ref = missing_ref, tname = tname)
                _is_empty_text(table.subheaders[i]) ? hs : "$(hs) ($(_render_text(table.subheaders[i], store, ctx; single_line = true, missing_ref = missing_ref, tname = tname)))"
            end
            for i in 1:ncols
        ]
    end
    println(buf, "| ", join(hdrs, " | "), " |")
    seps = [a === :l ? ":---" : (a === :c ? ":---:" : "---:") for a in table.align]
    println(buf, "| ", join(seps, " | "), " |")

    for (r_idx, r) in enumerate(table.rows)
        if r isa TableGroupRow
            fill_rest = join(fill("", ncols - 1), " | ")
            tail = ncols > 1 ? " | $(fill_rest) |" : " |"
            lbl = _render_text(r.label, store, ctx; single_line = true, missing_ref = missing_ref, tname = tname)
            emph = occursin('*', lbl) ? "_$(lbl)_" : "*$(lbl)*"
            println(buf, "| ", emph, tail)
        else
            cells = [_render_cell(r[c], table.align[c], store, ctx; missing_ref = missing_ref, tname = tname) for c in 1:ncols]
            if table.indent_rows[r_idx]
                cells[1] = "  " * cells[1]
            end
            println(buf, "| ", join(cells, " | "), " |")
        end
    end

    if !_is_empty_text(table.caption)
        lbl = isempty(table.label) ? "" : " {#$(replace(table.label, ":" => "-"))}"
        println(buf)
        println(buf, ": $(_render_text(table.caption, store, ctx; missing_ref = missing_ref, tname = tname))$(lbl)")
    end
    if !_is_empty_text(table.note)
        nlbl = escape_text(ctx, ctx.cfg.note_label)
        println(buf)
        print(buf, "*$(nlbl)* $(_render_text(table.note, store, ctx; missing_ref = missing_ref, tname = tname))")
    end
    return rstrip(String(take!(buf)))
end

function _render_table_typst(table::ReportTable, store, style, ncols::Int; missing_ref::Symbol = :error)::String
    ctx = RenderContext(style, :typst)
    tname = table.name
    buf = IOBuffer()
    al_map = Dict(:l => "left", :c => "center", :r => "right", :S => "right")
    al_str = "(" * join([get(al_map, a, "left") for a in table.align], ", ") * ")"
    cols_str = string(ncols)

    println(buf, "#figure(")
    !_is_empty_text(table.caption) && println(buf, "  caption: [$(_render_text(table.caption, store, ctx; missing_ref = missing_ref, tname = tname))],")
    println(buf, "  table(")
    println(buf, "    columns: $(cols_str),")
    println(buf, "    align: $(al_str),")
    println(buf, "    stroke: none,")
    println(buf, "    table.hline(),")
    println(buf, "    table.header(")
    if !isempty(table.spanners)
        sp_cells = String[]
        c = 1
        while c <= ncols
            sp = _spanner_at(table.spanners, c)
            if !isnothing(sp)
                lbl, rng = first(sp), last(sp)
                ls = _render_text(lbl, store, ctx; missing_ref = missing_ref, tname = tname)
                push!(sp_cells, "table.cell(colspan: $(length(rng)), align: center)[$(ls)]")
                c = last(rng) + 1
            else
                push!(sp_cells, "[]")
                c += 1
            end
        end
        println(buf, "      ", join(sp_cells, ", "), ",")
        for (_, rng) in table.spanners
            println(buf, "      table.hline(start: $(first(rng) - 1), end: $(last(rng)), stroke: 0.4pt),")
        end
    end
    println(buf, "      ", join(["[$(_render_text(h, store, ctx; missing_ref = missing_ref, tname = tname))]" for h in table.headers], ", "), ",")
    if !isnothing(table.subheaders)
        println(buf, "      ", join(["[$(_render_text(sh, store, ctx; missing_ref = missing_ref, tname = tname))]" for sh in table.subheaders], ", "), ",")
    end
    println(buf, "    ),")
    println(buf, "    table.hline(stroke: 0.5pt),")

    for (r_idx, r) in enumerate(table.rows)
        if r isa TableGroupRow
            println(buf, "    table.cell(colspan: $(ncols))[#emph[$(_render_text(r.label, store, ctx; missing_ref = missing_ref, tname = tname))]],")
        else
            cells = [_render_cell(r[c], table.align[c], store, ctx; missing_ref = missing_ref, tname = tname) for c in 1:ncols]
            if table.indent_rows[r_idx]
                cells[1] = "#h(1em)" * cells[1]
            end
            println(buf, "    ", join(["[$(c)]" for c in cells], ", "), ",")
        end
    end

    println(buf, "    table.hline(),")
    println(buf, "  )")
    print(buf, ")")
    if !isempty(table.label)
        print(buf, " <$(replace(table.label, ":" => "-"))>")
    end
    if !_is_empty_text(table.note)
        nlbl = escape_text(ctx, ctx.cfg.note_label)
        print(buf, "\n#par[#text(size: 0.85em)[#emph[$(nlbl)] $(_render_text(table.note, store, ctx; missing_ref = missing_ref, tname = tname))]]")
    end
    return String(take!(buf))
end

function _render_table_html(table::ReportTable, store, style, ncols::Int; missing_ref::Symbol = :error)::String
    ctx = RenderContext(style, :html)
    tname = table.name
    buf = IOBuffer()
    al_css(a) = a === :l ? "left" : (a === :c ? "center" : "right")

    id_attr = isempty(table.label) ? "" : " id=\"$(escape_text(ctx, replace(table.label, ":" => "-")))\""
    println(buf, "<table class=\"reportfun-table\"$(id_attr) style=\"border-collapse:collapse; border-top:2px solid currentColor; border-bottom:2px solid currentColor;\">")
    if !_is_empty_text(table.caption)
        println(buf, "  <caption style=\"caption-side:top; text-align:left; font-weight:bold; margin-bottom:0.4em;\">$(_render_text(table.caption, store, ctx; missing_ref = missing_ref, tname = tname))</caption>")
    end
    println(buf, "  <thead>")
    if !isempty(table.spanners)
        print(buf, "    <tr>")
        c = 1
        while c <= ncols
            sp = _spanner_at(table.spanners, c)
            if !isnothing(sp)
                lbl, rng = first(sp), last(sp)
                ls = _render_text(lbl, store, ctx; missing_ref = missing_ref, tname = tname)
                print(buf, "<th colspan=\"$(length(rng))\" style=\"text-align:center; padding:4px 8px; border-bottom:1px solid currentColor;\">$(ls)</th>")
                c = last(rng) + 1
            else
                print(buf, "<th></th>")
                c += 1
            end
        end
        println(buf, "</tr>")
    end
    hdr_border = isnothing(table.subheaders) ? " border-bottom:1px solid currentColor;" : ""
    print(buf, "    <tr>")
    for i in 1:ncols
        hs = _render_text(table.headers[i], store, ctx; missing_ref = missing_ref, tname = tname)
        ha = (i == 1 && table.align[1] === :l) ? "left" : "center"
        print(buf, "<th style=\"text-align:$(ha); padding:4px 8px;$(hdr_border)\">$(hs)</th>")
    end
    println(buf, "</tr>")
    if !isnothing(table.subheaders)
        print(buf, "    <tr>")
        for i in 1:ncols
            shs = _is_empty_text(table.subheaders[i]) ? "" : _render_text(table.subheaders[i], store, ctx; missing_ref = missing_ref, tname = tname)
            ha = (i == 1 && table.align[1] === :l) ? "left" : "center"
            print(buf, "<th style=\"text-align:$(ha); padding:2px 8px 4px; font-weight:normal; border-bottom:1px solid currentColor;\">$(shs)</th>")
        end
        println(buf, "</tr>")
    end
    println(buf, "  </thead>")
    println(buf, "  <tbody>")
    for (r_idx, r) in enumerate(table.rows)
        if r isa TableGroupRow
            ls = _render_text(r.label, store, ctx; missing_ref = missing_ref, tname = tname)
            pt = r.add_space && r_idx > 1 ? "8px" : "4px"
            println(buf, "    <tr><td colspan=\"$(ncols)\" style=\"text-align:left; font-style:italic; padding:$(pt) 8px 2px 0;\">$(ls)</td></tr>")
        else
            print(buf, "    <tr>")
            for c in 1:ncols
                cs = _render_cell(r[c], table.align[c], store, ctx; missing_ref = missing_ref, tname = tname)
                pl = (c == 1 && table.indent_rows[r_idx]) ? "1.5em" : "8px"
                print(buf, "<td style=\"text-align:$(al_css(table.align[c])); padding:3px 8px 3px $(pl);\">$(cs)</td>")
            end
            println(buf, "</tr>")
        end
    end
    println(buf, "  </tbody>")
    print(buf, "</table>")
    if !_is_empty_text(table.note)
        nlbl = escape_text(ctx, ctx.cfg.note_label)
        print(buf, "\n<p class=\"reportfun-note\" style=\"font-size:0.85em; margin-top:0.4em;\"><em>$(nlbl)</em> $(_render_text(table.note, store, ctx; missing_ref = missing_ref, tname = tname))</p>")
    end
    return String(take!(buf))
end

function _pad_text(s::AbstractString, w::Int, align::Symbol)::String
    len = textwidth(s)
    pad = max(0, w - len)
    align === :l && return String(s) * repeat(' ', pad)
    align === :r && return repeat(' ', pad) * String(s)
    left = pad ÷ 2
    return repeat(' ', left) * String(s) * repeat(' ', pad - left)
end

function _render_table_text(table::ReportTable, store, style, ncols::Int; missing_ref::Symbol = :error)::String
    ctx = RenderContext(style, :text)
    tname = table.name
    hdrs = [_render_text(h, store, ctx; single_line = true, missing_ref = missing_ref, tname = tname) for h in table.headers]
    subh = isnothing(table.subheaders) ? nothing : [_render_text(h, store, ctx; single_line = true, missing_ref = missing_ref, tname = tname) for h in table.subheaders]

    rendered_rows = Any[]
    for (r_idx, r) in enumerate(table.rows)
        if r isa TableGroupRow
            push!(rendered_rows, (:group, _render_text(r.label, store, ctx; single_line = true, missing_ref = missing_ref, tname = tname), r.add_space))
        else
            cells = [_render_cell(r[c], table.align[c], store, ctx; missing_ref = missing_ref, tname = tname) for c in 1:ncols]
            table.indent_rows[r_idx] && (cells[1] = "  " * cells[1])
            push!(rendered_rows, (:row, cells))
        end
    end

    widths = [textwidth(h) for h in hdrs]
    if !isnothing(subh)
        for i in 1:ncols
            widths[i] = max(widths[i], textwidth(subh[i]))
        end
    end
    for rr in rendered_rows
        rr[1] === :row || continue
        for i in 1:ncols
            widths[i] = max(widths[i], textwidth(rr[2][i]))
        end
    end
    sp_labels = Tuple{String,UnitRange{Int}}[]
    for (lbl, rng) in table.spanners
        ls = _render_text(lbl, store, ctx; single_line = true, missing_ref = missing_ref, tname = tname)
        push!(sp_labels, (ls, rng))
        span_w = sum(widths[c] for c in rng) + 2 * (length(rng) - 1)
        if textwidth(ls) > span_w
            widths[last(rng)] += textwidth(ls) - span_w
        end
    end

    total_w = sum(widths) + 2 * (ncols - 1)
    for rr in rendered_rows
        rr[1] === :group && (total_w = max(total_w, textwidth(rr[2])))
    end
    rule = repeat('─', total_w)

    buf = IOBuffer()
    if !_is_empty_text(table.caption)
        println(buf, _render_text(table.caption, store, ctx; missing_ref = missing_ref, tname = tname))
    end
    println(buf, rule)

    if !isempty(sp_labels)
        sp_line = String[]
        sp_rule = String[]
        c = 1
        while c <= ncols
            idx = findfirst(p -> first(p[2]) == c, sp_labels)
            if !isnothing(idx)
                ls, rng = sp_labels[idx]
                sw = sum(widths[j] for j in rng) + 2 * (length(rng) - 1)
                push!(sp_line, _pad_text(ls, sw, :c))
                push!(sp_rule, repeat('─', sw))
                c = last(rng) + 1
            else
                push!(sp_line, repeat(' ', widths[c]))
                push!(sp_rule, repeat(' ', widths[c]))
                c += 1
            end
        end
        println(buf, rstrip(join(sp_line, "  ")))
        println(buf, rstrip(join(sp_rule, "  ")))
    end

    hdr_al = [i == 1 && table.align[1] === :l ? :l : (table.align[i] === :S ? :r : table.align[i]) for i in 1:ncols]
    println(buf, rstrip(join([_pad_text(hdrs[i], widths[i], hdr_al[i]) for i in 1:ncols], "  ")))
    if !isnothing(subh)
        println(buf, rstrip(join([_pad_text(subh[i], widths[i], hdr_al[i]) for i in 1:ncols], "  ")))
    end
    println(buf, rule)

    seen_group = false
    for rr in rendered_rows
        if rr[1] === :group
            seen_group && rr[3] && println(buf)
            println(buf, rr[2])
            seen_group = true
        else
            cells = rr[2]
            al_cell(a) = a === :S ? :r : a
            println(buf, rstrip(join([_pad_text(cells[i], widths[i], al_cell(table.align[i])) for i in 1:ncols], "  ")))
        end
    end
    print(buf, rule)
    if !_is_empty_text(table.note)
        print(buf, "\n$(ctx.cfg.note_label) $(_render_text(table.note, store, ctx; missing_ref = missing_ref, tname = tname))")
    end
    return String(take!(buf))
end

# ── Rich MIME display for ReportTable (REPL, Pluto, Jupyter, Quarto-Julia) ──────────────

Base.show(io::IO, tbl::ReportTable) = print(io, "ReportTable(", repr(tbl.name), ", $(length(tbl.rows))×$(length(tbl.headers)))")
Base.show(io::IO, ::MIME"text/plain", tbl::ReportTable) = print(io, render_table(tbl; target = :text, missing_ref = :placeholder))
Base.show(io::IO, ::MIME"text/html", tbl::ReportTable) = print(io, render_table(tbl; target = :html, missing_ref = :placeholder))
Base.show(io::IO, ::MIME"text/markdown", tbl::ReportTable) = print(io, render_table(tbl; target = :markdown, missing_ref = :placeholder))
Base.show(io::IO, ::MIME"text/latex", tbl::ReportTable) = print(io, render_table(tbl; target = :latex, missing_ref = :placeholder))

