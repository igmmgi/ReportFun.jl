# Publication table construction and rendering (LaTeX booktabs/threeparttable, Markdown/Quarto, Typst)

"""
    ReportTable(headers, rows; subheaders = nothing, align = nothing,
                indent_rows = nothing, caption = "", label = "", note = "",
                note_macro = :tablenotes, source = nothing)
    ReportTable(name, headers, rows; kwargs...)
    ReportTable(table_source; headers = nothing, columns = nothing, digits = 2, kwargs...)
    ReportTable(name, table_source; kwargs...)

Construct a publication-ready statistical table from explicit rows (supporting [`ReportRef`](@ref)
cells, `nothing`/`missing` em-dash placeholders, and [`TableGroupRow`](@ref) section headers)
or from any `Tables.jl`-compatible table (e.g. `DataFrame`, `Vector{<:NamedTuple}`).
Pass `report!("anova_summary", ReportTable(headers, rows; ...))` or `df |> report!("summary"; ...)`
to record it under a name.

Headers, subheaders, group labels, string cells, captions, and notes are target-agnostic:
plain Unicode strings (e.g. `"Condition × Dose"`, `"Accuracy (%)"`, `"Amplitude (μV)"`) are
escaped automatically for each output format; pass a `Symbol` (e.g. `:p`, `:etap2`, `:bf01`),
a `Pair` for a symbol with degrees of freedom (e.g. `:F => (1, 46)`, `:t => 46`), a `Tuple`
to mix plain text and symbols (e.g. `(:M, " (", :SD, ") [μV]")`), or `ReportFun.RawTarget`
for raw per-target markup.
"""
ReportTable(headers::AbstractVector, rows::AbstractVector; kwargs...) = ReportTable("", headers, rows; kwargs...)

_norm_cell(c) = c isa Pair{Symbol} ? Sym(c.first, c.second) : (c isa Tuple ? RichText(Any[c...]) : c)

function ReportTable(
    name::AbstractString,
    headers::AbstractVector,
    rows::AbstractVector;
    subheaders::Union{AbstractVector,Nothing} = nothing,
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    indent_rows::Union{AbstractVector{Bool},Nothing} = nothing,
    caption = "",
    label::AbstractString = "",
    note = "",
    note_macro::Symbol = :tablenotes,
    source::Union{AbstractString,Nothing} = nothing,
)
    ncols = length(headers)
    ncols >= 1 || throw(ArgumentError("ReportTable requires at least 1 column"))
    if !isnothing(subheaders)
        length(subheaders) == ncols || throw(ArgumentError("subheaders length must match headers ($ncols)"))
    end
    al = isnothing(align) ? vcat([:l], fill(:r, ncols - 1)) : collect(align)
    length(al) == ncols || throw(ArgumentError("align length must match headers ($ncols)"))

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
    )
end

ReportTable(tbl; kwargs...) = ReportTable("", tbl; kwargs...)

function ReportTable(
    name::AbstractString,
    tbl;
    headers::Union{AbstractVector,Nothing} = nothing,
    columns::Union{AbstractVector{Symbol},Nothing} = nothing,
    digits::Union{Int,Dict{Symbol,Int}} = 2,
    signed_cols = Set{Symbol}(),
    p_cols = Set{Symbol}(),
    bounded_cols = Set{Symbol}(),
    kwargs...,
)
    Tables.istable(tbl) || throw(ArgumentError("Expected a Tables.jl-compatible table for ReportTable"))
    rt = Tables.rowtable(tbl)
    isempty(rt) && throw(ArgumentError("Cannot build ReportTable from an empty table"))
    all_cols = collect(Symbol, propertynames(first(rt)))
    cols = isnothing(columns) ? all_cols : collect(Symbol, columns)
    hdrs = isnothing(headers) ? TableText[string(c) for c in cols] : TableText[_norm_text(h) for h in headers]
    s_set = Set{Symbol}(signed_cols)
    p_set = Set{Symbol}(p_cols)
    b_set = Set{Symbol}(bounded_cols)

    rows = Vector{Any}()
    for r in rt
        cells = Any[]
        for c in cols
            v = getproperty(r, c)
            if ismissing(v) || isnothing(v)
                push!(cells, nothing)
            elseif v isa AbstractFloat
                d = digits isa Dict ? get(digits, c, 2) : digits
                push!(cells, (; __num__ = Float64(v), digits = d, signed = (c in s_set), is_p = (c in p_set), bounded = (c in b_set)))
            elseif v isa Symbol
                push!(cells, string(v))
            else
                push!(cells, v)
            end
        end
        push!(rows, cells)
    end
    return ReportTable(name, hdrs, rows; kwargs...)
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
    isnothing(store) && throw(ArgumentError("ReportStore required to resolve ReportRef(\"$(ref.key)\")"))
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
    if isnothing(c) || ismissing(c)
        return dash()
    elseif c isa ReportRef
        return _resolve_ref(c, store, ctx, missing_ref, tname)
    elseif c isa Union{Sym,RichText,RawTarget}
        return _render_text(c, store, ctx; single_line = (t === :markdown), missing_ref = missing_ref, tname = tname)
    elseif (c isa NamedTuple && hasproperty(c, :__num__)) || (c isa AbstractDict && haskey(c, "__num__"))
        get_(k, default) = c isa NamedTuple ? (hasproperty(c, k) ? getproperty(c, k) : default) : get(c, string(k), default)
        v = Float64(get_(:__num__, NaN))
        isnan(v) && return dash()
        Bool(get_(:is_p, false)) && return fmt_p(ctx, v).cell
        s = fmt_num(ctx, v; digits = Int(get_(:digits, ctx.cfg.stat_digits)),
                    bounded = Bool(get_(:bounded, false)), signed = Bool(get_(:signed, false)))
        return cell(ctx, s)
    elseif c isa Integer && !(c isa Bool)
        return fmt_int(ctx, c)
    elseif c isa AbstractFloat
        isnan(c) && return dash()
        return cell(ctx, fmt_num(ctx, c; digits = ctx.cfg.stat_digits))
    else
        s = escape_text(ctx, string(c))
        return t === :markdown ? replace(s, '\n' => ' ') : s
    end
end

"""
    render_table(table_name::AbstractString; style = nothing, target::Symbol = :latex) -> String
    render_table(store::ReportStore, table_name::AbstractString; style = store.style, target::Symbol = :latex) -> String
    render_table(table::ReportTable, store = nothing; style = APA7(), target::Symbol = :latex) -> String

Render `table` as LaTeX (`booktabs` + `threeparttable`), Markdown/Quarto, or Typst markup.
When called with just `table_name`, looks up the table in the active store (`report()`).
"""
function render_table(
    table_name::AbstractString;
    style::Union{AbstractReportStyle,Nothing} = nothing,
    target::Symbol = :latex,
)::String
    sess = _active_session()
    st = sess.store
    k = String(table_name)
    if !haskey(st.tables, k)
        pk = _apply_prefix(sess, k)
        haskey(st.tables, pk) && (k = pk)
    end
    return render_table(st, k; style = isnothing(style) ? st.style : style, target = target)
end

function render_table(
    store::ReportStore,
    table_name::AbstractString;
    style::AbstractReportStyle = store.style,
    target::Symbol = :latex,
)::String
    haskey(store.tables, String(table_name)) || throw(KeyError("Table '$table_name' not found in ReportStore"))
    return render_table(store.tables[String(table_name)], store; style = style, target = target)
end

function render_table(
    table::ReportTable,
    store::Union{ReportStore,Nothing} = nothing;
    style::AbstractReportStyle = isnothing(store) ? APA7() : store.style,
    target::Symbol = :latex,
    missing_ref::Symbol = :error,
)::String
    ncols = length(table.headers)
    if target === :latex
        return _render_table_latex(table, store, style, ncols; missing_ref = missing_ref)
    elseif target === :markdown
        return _render_table_markdown(table, store, style, ncols; missing_ref = missing_ref)
    elseif target === :typst
        return _render_table_typst(table, store, style, ncols; missing_ref = missing_ref)
    else
        throw(ArgumentError("Unsupported table target :$target. Expected :latex, :markdown, or :typst."))
    end
end

function _render_table_latex(table::ReportTable, store, style, ncols::Int; missing_ref::Symbol = :error)::String
    ctx = RenderContext(style, :latex)
    tname = table.name
    buf = IOBuffer()
    colspec = "@{}" * join(string.(table.align), "") * "@{}"
    println(buf, "\\begin{table}[htbp]")
    println(buf, "  \\centering")
    println(buf, "  \\begin{threeparttable}")
    !_is_empty_text(table.caption) && println(buf, "    \\caption{$(_render_text(table.caption, store, ctx; missing_ref = missing_ref, tname = tname))}")
    !isempty(table.label) && println(buf, "    \\label{$(table.label)}")
    println(buf, "    \\footnotesize")
    println(buf, "    \\begin{tabular}{$(colspec)}")
    println(buf, "      \\toprule")

    hdr_cells = [
        begin
            hs = _render_text(table.headers[i], store, ctx; missing_ref = missing_ref, tname = tname)
            i == 1 && table.align[1] === :l ? hs : "\\multicolumn{1}{c}{$(hs)}"
        end
        for i in 1:ncols
    ]
    println(buf, "      ", join(hdr_cells, " & "), " \\\\")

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
        println(buf, "      ", join(sub_cells, " & "), " \\\\")
    end
    println(buf, "      \\midrule")

    seen_group = false
    for (r_idx, r) in enumerate(table.rows)
        if r isa TableGroupRow
            if seen_group && r.add_space
                println(buf, "      \\addlinespace")
            end
            println(buf, "      \\multicolumn{$(ncols)}{@{}l}{\\textit{$(_render_text(r.label, store, ctx; missing_ref = missing_ref, tname = tname))}} \\\\")
            seen_group = true
        else
            cells = [_render_cell(r[c], table.align[c], store, ctx; missing_ref = missing_ref, tname = tname) for c in 1:ncols]
            if table.indent_rows[r_idx]
                cells[1] = "\\quad " * cells[1]
            end
            println(buf, "      ", join(cells, " & "), " \\\\")
        end
    end

    println(buf, "      \\bottomrule")
    println(buf, "    \\end{tabular}")
    if !_is_empty_text(table.note)
        note_s = _render_text(table.note, store, ctx; missing_ref = missing_ref, tname = tname)
        if table.note_macro === :tablenote
            println(buf, "    \\tablenote{$(note_s)}")
        else
            println(buf, "    \\begin{tablenotes}[para,flushleft]")
            println(buf, "      \\footnotesize \\textit{Note.} $(note_s)")
            println(buf, "    \\end{tablenotes}")
        end
    end
    println(buf, "  \\end{threeparttable}")
    print(buf, "\\end{table}")
    return String(take!(buf))
end

function _render_table_markdown(table::ReportTable, store, style, ncols::Int; missing_ref::Symbol = :error)::String
    ctx = RenderContext(style, :markdown)
    tname = table.name
    buf = IOBuffer()
    hdrs = if isnothing(table.subheaders)
        [_render_text(h, store, ctx; single_line = true, missing_ref = missing_ref, tname = tname) for h in table.headers]
    else
        [
            begin
                hs = _render_text(table.headers[i], store, ctx; single_line = true, missing_ref = missing_ref, tname = tname)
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
        println(buf)
        print(buf, "*Note.* $(_render_text(table.note, store, ctx; missing_ref = missing_ref, tname = tname))")
    end
    return rstrip(String(take!(buf)))
end

function _render_table_typst(table::ReportTable, store, style, ncols::Int; missing_ref::Symbol = :error)::String
    ctx = RenderContext(style, :typst)
    tname = table.name
    buf = IOBuffer()
    al_map = Dict(:l => "left", :c => "center", :r => "right")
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
        print(buf, "\n#par[#text(size: 0.85em)[#emph[Note.] $(_render_text(table.note, store, ctx; missing_ref = missing_ref, tname = tname))]]")
    end
    return String(take!(buf))
end

